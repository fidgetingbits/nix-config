# Asus Zenbook Flip S13 UX371E
{
  lib,
  pkgs,
  config,
  namespace,
  ...
}:
rec {
  imports = lib.flatten [
    #inputs.nixos-hardware.nixosModules.asus-zenbook-ux371
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files
  ];

  wifi = {
    enable = true;
    roaming = config.hostSpec.isRoaming;
  };

  # Just set the console font, don't mess with the font settings
  #console.font = lib.mkDefault "${pkgs.terminus_font}/share/consolefonts/ter-v32n.psf.gz";
  console.earlySetup = lib.mkDefault true;

  # Setup keyfile
  boot.initrd.secrets = {
    "/crypto_keyfile.bin" = null;
  };

  # Enable swap on luks
  boot.supportedFilesystems = [ "ntfs" ];

  environment.systemPackages = lib.attrValues {
    inherit (pkgs)
      # gnupg - see yubikey.nix
      paperkey # printed gpg key backup utility
      pinentry-curses # for gpg-agent
      pinentry-gnome3 # for gpg-agent
      ;
  };
  ${namespace} = {
    tpmSshKeys.enable = true;
    # services.syncthing.enable = true;
    keyd.enable = true;
    locale.enable = true;
    gnome.enable = true;
    icons.enable = true;
    podman.enable = true;
    wireshark.enable = true;
    resolved.enable = true;
    startpage.enable = true;
    distributed-builds.enable = true;
    fonts.enable = true;
    logind.enable = true;
    services.backup = {
      enable = true;
      borgBackupStartTime = "*-*-* 09:00:00";
      # This is only relevant while I'm not using btrfs subvolume backup
      borgExcludes = [ "${config.hostSpec.home}/movies" ];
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

  #  virtualisation.appvm = {
  #    enable = true;
  #    user = config.hostSpec.primaryUsername;
  #  };

  # Bluetooth
  services.blueman.enable = true;
}
