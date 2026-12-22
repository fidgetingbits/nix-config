# Currently just mirroring suggestions from the wiki for now
# https://wiki.nixos.org/wiki/NixOS_Hardening
# Also poking at some stuff mentioned here:
# https://github.com/NarrativeScience-old/nixpkgs/blob/cc6cf0a96a627e678ffc996a8f9d1416200d6c81/nixos/modules/profiles/hardened.nix#L25
# Use https://github.com/a13xp0p0v/kernel-hardening-checker/ as guideline for more options
{
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.hardening;
in
{
  options.${namespace}.hardening = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = !config.hostSpec.isMinimal;
      description = "Cheap kernel hardening: boot params, module blocklist and sysctls";
    };
    memoryDebugChecks = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Also enable slub_debug=FZP and page_poison=1. They catch more heap bugs
        but slow allocation-heavy work, so they are opt-in per host.
      '';
    };
  };

  config = lib.mkIf cfg.enable {

    # Makes userland exploitation of memory-corruption bugs more difficult
    # FIXME: Disable until firefox/chromium/etc is wrapped
    # environment.memoryAllocator.provider = "graphene-hardened";

    # Makes slab and buddy allocator exploitation more difficult.
    boot.kernelParams =
      lib.optionals cfg.memoryDebugChecks [
        # Slab/slub sanity checks, redzoning, and poisoning
        "slub_debug=FZP"

        # Overwrite free'd memory
        "page_poison=1"
      ]
      ++ [
        # Disable slab merging to make certain heap overflow attacks harder
        "slab_nomerge"

        # Disable legacy virtual syscalls
        "vsyscall=none"

        # Enable page allocator randomization
        "page_alloc.shuffle=1"

        # Don't leak kernel addresses in logs
        "hash_pointers=always"
      ];

    # Preventing the loading of modules helps prevents exposure to privilege
    # escalation via kernel bugs, as well as (in theory) reducing the
    # availability of certain exploit primitives
    boot.blacklistedKernelModules = [
      # Obscure network protocols
      "ax25"
      "netrom"
      "rose"

      # Old or rare or insufficiently audited filesystems
      "adfs"
      "affs"
      "bfs"
      "befs"
      "cramfs"
      "efs"
      "erofs"
      "exofs"
      "freevxfs"
      "f2fs"
      "hfs"
      "hpfs"
      "jfs"
      "minix"
      "nilfs2"
      "qnx4"
      "qnx6"
      "sysv"
      "ufs"
    ];

    # Allowing users to mmap() memory starting at virtual address 0 can turn a
    # NULL dereference bug in the kernel into code execution with elevated
    # privilege.  Mitigate by enforcing a minimum base addr beyond the NULL memory
    # space.  This breaks applications that require mapping the 0 page, such as
    # dosemu or running 16bit applications under wine.  It also breaks older
    # versions of qemu.
    #
    # The value is taken from the KSPP recommendations (Debian uses 4096).
    boot.kernel.sysctl."vm.mmap_min_addr" = lib.mkDefault 65536;
    boot.kernel.sysctl."kernel.kptr_restrict" = lib.mkOverride 500 2;
  };
}
