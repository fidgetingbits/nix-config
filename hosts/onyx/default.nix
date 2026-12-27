# Asus Zenbook Flip S13 UX371E
{
  lib,
  namespace,
  ...
}:
{
  imports = lib.flatten [
    #inputs.nixos-hardware.nixosModules.asus-zenbook-ux371
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files
  ];

  boot.supportedFilesystems = [ "ntfs" ];

  stylix.polarity = "light";

  ${namespace} = {
    # services.syncthing.enable = true;
    keyd.enable = true;
    boot-screen = {
      enable = true;
      scenes = [ "campfire" ];
    };
    luks-keyring-unlock.enable = true;
    locale.enable = true;
    gnome.enable = true;
    icons.enable = true;
    resolved.enable = true;
    fonts.enable = true;
    services.nginx.enable = false; # On by default, but nothing here needs it
    services.backup = {
      enable = true;
      borgBackupStartTime = "*-*-* 09:00:00";
    };
  };

  # For explanations of these options, see
  # https://github.com/CryoByte33/steam-deck-utilities/blob/main/docs/tweak-explanation.md
  boot.kernel.sysctl = {
    # Was getting crazy cpu stuttering from kcompactd0 which this seems to largely fix
    "vm.compaction_proactiveness" = 0;
    "vm.extfrag_threshold" = 1000;
    # This is to stop kswapd0 which noticably stuttered after kcompactd0 lag went away
    "vm.swappiness" = 1;
    "vm.page_lock_unfairness" = 1;
    # See https://wiki.archlinux.org/title/Intel_graphics
    "dev.i915.perf_stream_paranoid" = 0; # Allow non-root users to access i915 perf streams
  };
  # Others noted khugepaged causes issues after the above was disabled, so also disabling that.
  system.activationScripts.sysfs.text = ''
    echo advise > /sys/kernel/mm/transparent_hugepage/shmem_enabled
    echo never > /sys/kernel/mm/transparent_hugepage/defrag
    echo 0 > /sys/kernel/mm/transparent_hugepage/khugepaged/defrag
  '';
}
