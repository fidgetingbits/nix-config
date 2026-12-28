{
  pkgs,
  inputs,
  config,
  options,
  lib,
  ...
}:
{
  imports = [
    inputs.stylix.nixosModules.stylix
  ];

  config = lib.mkMerge [
    # Every Home Manager user always gets the stylix HM module, so any HM module
    # (ours or introdus's) can set `stylix.*` behind an `mkIf` without caring
    # whether this host is styled.
    (lib.optionalAttrs (options ? home-manager) {
      home-manager.sharedModules = lib.mkIf (!config.stylix.enable) (
        [ inputs.stylix.homeModules.stylix ]
        # stylix's overlays default to on even while stylix is disabled, and HM
        # complains about nixpkgs.overlays with useGlobalPkgs. so have to disable
        ++ lib.optional config.home-manager.useGlobalPkgs { stylix.overlays.enable = false; }
      );
    })

    (lib.mkIf config.hostSpec.isAutoStyled {
      stylix = {
        enable = true;

        # Don't complain about version mismatch, since stylix updates slower than nixpkgs
        enableReleaseChecks = false;
        autoEnable = true;
        opacity.terminal = 1.0;
        polarity = lib.mkIf (lib.hasSuffix "-latte" config.hostSpec.theme) (lib.mkDefault "light");
        base16Scheme = "${pkgs.base16-schemes}/share/themes/${config.hostSpec.theme}.yaml";
        # FIXME: This needs to be synchronized with fonts.nix
        fonts = rec {
          monospace = {
            name = "FiraMono Nerd Font";
            package = pkgs.nerd-fonts.fira-mono;
          };
          sansSerif = monospace;
          serif = monospace;
          emoji = {
            package = pkgs.noto-fonts-color-emoji;
            name = "Noto Color Emoji";
          };
        };
        image = config.hostSpec.wallpaper;
      };
    })
  ];
}
