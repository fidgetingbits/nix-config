# Our own animated boot screens.
#
# campfire: friends in a painted forest walk to the fire with every character of
#   the LUKS passphrase. Once the disk is unlocked they dance, and the stars
#   connect into the host's name.
# shards: a cut gem in stylix's colours floats in loose shards, which snap
#   together on unlock.
# sumikko: a wallpaper of the Sumikko Gurashi characters making sushi comes to
#   life. A nigiri hops onto a new dot with every character of the passphrase.
#
# With more than one scene, every boot picks one at random. menu.enable also
# themes the boot menu to match sumikko.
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

  # Draw at the resolution of the screen, since Plymouth is slow at scaling. The
  # scenes are laid out for 1080p.
  zoom =
    config.${namespace}.monitors
    |> lib.mapAttrsToList (_: monitor: monitor.height / 1080.0)
    |> lib.foldl' lib.max 1.0;

  settings = {
    campfire = {
      inherit (cfg) label;
      inherit zoom;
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
    sumikko = {
      inherit zoom;
      picture = "${cfg.wallpaper}";
      inherit (cfg) prompt;
      # Rounded like the logo, and made for Traditional Chinese
      font = "${pkgs.fetchurl {
        url = "https://github.com/justfont/open-huninn-font/releases/download/v2.1/jf-openhuninn-2.1.ttf";
        hash = "sha256-nVv0ky0x/pTBjNjP3cmLwbFM4Q9ONUxoIXnbKQqZyCU=";
      }}";
    };
  };

  python = pkgs.python3.withPackages (ps: [
    ps.numpy
    ps.pillow
  ]);

  menuWidth = toString (lib.floor (1920 * zoom));
  menuHeight = toString (lib.floor (1080 * zoom));
  menuWallpaper = pkgs.runCommand "boot-menu.png" { nativeBuildInputs = [ python ]; } ''
    python3 ${./sumikko/menu.py} ${cfg.wallpaper} $out ${menuWidth} ${menuHeight}
  '';

  drawScene =
    scene:
    pkgs.runCommand "boot-screen-${scene}"
      {
        nativeBuildInputs = [
          python
          pkgs.imagemagick
          pkgs.resvg
        ];
        settings = lib.toJSON settings.${scene};
        passAsFile = [ "settings" ];
      }
      ''
        mkdir -p $out/${scene}
        python3 ${./${scene}/generate.py} $settingsPath $out/${scene} $out/scene.script ${./${scene}/scene.script}
        cd $out/${scene}
        shopt -s nullglob
        for svg in *.svg; do
          resvg --zoom ${if scene == "shards" then "1" else toString zoom} \
            --skip-system-fonts --use-fonts-dir ${font.package}/share/fonts "$svg" "''${svg%.svg}.png"
          rm "$svg"
        done
        # Plymouth copies a BMP to the screen, but blends every pixel of a PNG
        if [[ -e background.png ]]; then
          magick background.png -alpha off -type truecolor BMP3:background.bmp
          rm background.png
        fi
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
    MonospaceFont=monospace ${toString (lib.floor (16 * zoom))}
    ConsoleLogTextColor=0x${config.lib.stylix.colors.base05}ff
    ConsoleLogBackgroundColor=0x${config.lib.stylix.colors.base00}
    EOF
  '';
in
{
  options.${namespace}.boot-screen = {
    enable = lib.mkEnableOption "our own animated boot screen";
    scenes = lib.mkOption {
      type = lib.types.nonEmptyListOf (lib.types.enum (lib.attrNames settings));
      default = [
        "campfire"
        "shards"
      ];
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
    wallpaper = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = lib.literalExpression "./sushi-party.jpg";
      description = ''
        The 1920x1080 "hand-rolled sushi party" wallpaper that the sumikko scene
        is cut from.
      '';
    };
    menu.enable = lib.mkEnableOption "Limine instead of systemd-boot, with a menu that matches the sumikko scene";
    prompt = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "請輸入磁碟密碼";
      description = ''
        What the sumikko scene shows instead of "Please enter passphrase for
        disk ...". It is drawn at build time, so it needs no font in the initrd.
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
      {
        assertion =
          (lib.elem "sumikko" cfg.scenes || cfg.menu.enable)
          -> cfg.wallpaper != null && lib.pathExists cfg.wallpaper;
        message = "The sumikko boot screen needs its picture: ${namespace}.boot-screen.wallpaper is not set or doesn't exist.";
      }
    ];

    introdus.plymouth.enable = true;
    stylix.targets = {
      plymouth.enable = false;
      limine.enable = !cfg.menu.enable;
    };
    boot.plymouth = {
      theme = "boot-screen";
      themePackages = [ theme ];
      # Its own guess of 2 for a small 4K screen makes it scale every picture up
      extraConfig = "DeviceScale=1";
    };

    # systemd-boot can't show a picture
    boot.loader = lib.mkIf cfg.menu.enable {
      systemd-boot.enable = lib.mkForce false;
      limine = {
        enable = true;
        maxGenerations = config.boot.loader.systemd-boot.configurationLimit;
        style =
          let
            white = "ffffff";
            brown = "7c5e48";
            red = "ef7058";
            # Eight terminal colors, of which the menu uses the first two
            palette = lib.concatStringsSep ";" (
              [
                brown
                red
              ]
              ++ lib.genList (_: brown) 6
            );
            fontScale = toString (lib.floor (1.5 * zoom));
          in
          {
            wallpapers = [ menuWallpaper ];
            interface = {
              resolution = "${menuWidth}x${menuHeight}";
              brandingColor = white; # Hidden, the wallpaper has a logo
              helpHidden = true;
              helpColor = brown;
              helpColorBright = red;
            };
            graphicalTerminal = {
              font.scale = "${fontScale}x${fontScale}";
              foreground = brown;
              brightForeground = brown;
              background = "ff${white}"; # Transparent
              brightBackground = white;
              inherit palette;
              brightPalette = palette;
              margin = lib.floor (60 * zoom);
              marginGradient = 0;
            };
          };
      };
    };
  };
}
