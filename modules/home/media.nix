{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.media;
in
{
  options.${namespace}.media.enable = lib.mkEnableOption "media tools and Spotify clients";

  config = lib.mkIf cfg.enable {
    home.packages = lib.attrValues {
      inherit (pkgs)
        ffmpeg
        spicetify-cli
        spotify-player
        ;
      inherit (pkgs.unstable)
        spotify # New enough to hopefully fix stack corruption spam
        ;
    };
  };
}
