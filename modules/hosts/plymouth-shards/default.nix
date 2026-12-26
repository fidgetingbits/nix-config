# Our own animated boot screen, coloured by stylix.
#
# A cut gem floats in loose shards. They drift closer with every character of
# the LUKS passphrase, and snap together once the disk is unlocked. After that,
# light sweeps over the facets until the desktop starts.
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.plymouth-shards;
  colors = config.lib.stylix.colors.withHashtag;
  font = config.stylix.fonts.sansSerif;

  theme =
    pkgs.runCommand "plymouth-shards"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.resvg
        ];
        passAsFile = [ "settings" ];
        settings = lib.toJSON {
          inherit (cfg) label;
          background = colors.base00;
          text = colors.base05;
          shine = if config.stylix.polarity == "light" then "#ffffff" else colors.base07;
          shade = if config.stylix.polarity == "light" then colors.base05 else colors.base01;
          accents = [
            colors.base0E
            colors.base0D
            colors.base0C
            colors.base0F
          ];
          font = font.name;
        };
      }
      ''
        dir=$out/share/plymouth/themes/shards
        mkdir -p $dir svg
        python3 ${./generate.py} $settingsPath svg $dir/shards.script ${./shards.script}
        for svg in svg/*.svg; do
          resvg --skip-system-fonts --use-fonts-dir ${font.package}/share/fonts \
            "$svg" "$dir/$(basename "$svg" .svg).png"
        done
        cat > $dir/shards.plymouth <<EOF
        [Plymouth Theme]
        Name=Shards
        ModuleName=script

        [script]
        ImageDir=$dir
        ScriptFile=$dir/shards.script
        EOF
      '';
in
{
  options.${namespace}.plymouth-shards = {
    enable = lib.mkEnableOption "the animated gem boot screen";
    label = lib.mkOption {
      type = lib.types.str;
      default = config.networking.hostName;
      defaultText = lib.literalExpression "config.networking.hostName";
      description = "Text shown under the gem.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.stylix.enable;
        message = "${namespace}.plymouth-shards takes its colours from stylix, so it needs hostSpec.isAutoStyled.";
      }
    ];

    introdus.plymouth.enable = true;
    stylix.targets.plymouth.enable = false;
    boot.plymouth = {
      theme = "shards";
      themePackages = [ theme ];
    };
  };
}
