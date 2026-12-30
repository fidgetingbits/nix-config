{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
{
  options.${namespace}.llm.assistants.enable =
    lib.mkEnableOption "Antigravity and Codex, signed in with the user's own account";

  config = lib.mkIf config.${namespace}.llm.assistants.enable {
    home.packages = lib.attrValues {
      inherit (pkgs.unstable)
        antigravity-hub # The desktop app. The code editor is antigravity-ide
        codex
        chatgpt # gui
        ;
    };
  };
}
