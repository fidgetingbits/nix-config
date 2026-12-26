# Our own animated boot screens.
#
# campfire: friends in a painted forest walk to the fire with every character of
#   the LUKS passphrase. Once the disk is unlocked they dance, and the stars
#   connect into the host's name.
# shards: a cut gem in stylix's colours floats in loose shards, which snap
#   together on unlock.
#
# With more than one scene, every boot picks one at random.
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.boot-screen;
  colors = config.lib.stylix.colors.withHashtag;
  font = config.stylix.fonts.sansSerif;
  isLight = config.stylix.polarity == "light";

  settings = {
    campfire = {
      inherit (cfg) label;
      pictures = lib.mapAttrs (_: picture: "${picture}") cfg.pictures;
    };
    shards = {
      inherit (cfg) label;
      background = colors.base00;
      text = colors.base05;
      shine = if isLight then "#ffffff" else colors.base07;
      shade = if isLight then colors.base05 else colors.base01;
      accents = [
        colors.base0E
        colors.base0D
        colors.base0C
        colors.base0F
      ];
      font = font.name;
    };
  };

  drawScene =
    scene:
    pkgs.runCommand "boot-screen-${scene}"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.resvg
        ];
        settings = lib.toJSON settings.${scene};
        passAsFile = [ "settings" ];
      }
      ''
        mkdir -p $out/${scene} svg
        python3 ${./${scene}/generate.py} $settingsPath svg $out/scene.script ${./${scene}/scene.script}
        for svg in svg/*.svg; do
          resvg --skip-system-fonts --use-fonts-dir ${font.package}/share/fonts \
            "$svg" "$out/${scene}/$(basename "$svg" .svg).png"
        done
      '';

  # A Plymouth theme has a single script, so the scenes become its branches
  theme = pkgs.runCommand "boot-screen" { } ''
    dir=$out/share/plymouth/themes/boot-screen
    mkdir -p $dir
    echo "scene = Math.Int(Math.Random() * ${toString (lib.length cfg.scenes)});" > $dir/boot-screen.script
    ${lib.concatStrings (
      lib.imap0 (index: scene: ''
        cp -r ${drawScene scene}/${scene} $dir/
        {
          echo "if (scene == ${toString index}) {"
          cat ${drawScene scene}/scene.script
          echo "}"
        } >> $dir/boot-screen.script
      '') cfg.scenes
    )}
    cat > $dir/boot-screen.plymouth <<EOF
    [Plymouth Theme]
    Name=Boot screen
    ModuleName=script

    [script]
    ImageDir=$dir
    ScriptFile=$dir/boot-screen.script
    EOF
  '';
in
{
  options.${namespace}.boot-screen = {
    enable = lib.mkEnableOption "our own animated boot screen";
    scenes = lib.mkOption {
      type = lib.types.nonEmptyListOf (lib.types.enum (lib.attrNames settings));
      default = lib.attrNames settings;
      defaultText = lib.literalExpression ''[ "campfire" "shards" ]'';
      example = [ "campfire" ];
      description = "Scenes to show. Every boot picks one of them at random.";
    };
    pictures = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      example = lib.literalExpression "{ pale = ./friend.png; }";
      description = ''
        PNGs to use instead of the drawn characters in the campfire scene, by
        name: pale, wanderer, hedgehog or mouse. They need a transparent
        background, and should look to the right.
      '';
    };
    label = lib.mkOption {
      type = lib.types.str;
      default = config.networking.hostName;
      defaultText = lib.literalExpression "config.networking.hostName";
      description = "Name shown in the scene.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.stylix.enable;
        message = "${namespace}.boot-screen replaces stylix's boot screen, so it needs hostSpec.isAutoStyled.";
      }
    ];

    introdus.plymouth.enable = true;
    stylix.targets.plymouth.enable = false;
    boot.plymouth = {
      theme = "boot-screen";
      themePackages = [ theme ];
    };
  };
}
