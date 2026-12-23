{
  config,
  lib,
  inputs,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.aws;
  sopsFolder = (lib.toString inputs.nix-secrets) + "/sops";
in
{
  options.${namespace}.aws.enable = lib.mkEnableOption "AWS and Kubernetes CLI tools and credentials";

  config = lib.mkIf cfg.enable {
    home.packages = lib.attrValues { inherit (pkgs) awscli2 eksctl kubectl; };

    sops = {
      secrets = {
        "cloud/aws_credentials" = {
          path = "${config.home.homeDirectory}/.aws/credentials";
          sopsFile = "${sopsFolder}/work.yaml";
        };
      };
    };
  };
}
