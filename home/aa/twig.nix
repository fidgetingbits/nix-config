{
  namespace,
  lib,
  ...
}:
{
  imports = [
    ./common/workstation.nix
  ];

  ${namespace} = {
    webcam.enable = true;
    llm = {
      # FIXME: Setup the actual llama-swap
      providerHosts = [ "twig" ];
      defaultProvider = lib.mkDefault "twig";
    };
    atuin = {
      enable = true;
      sync.enable = false;
    };
  };

  programs.voxtype.settings = {
    engine = "parakeet";
    parakeet.model = "parakeet-tdt-0.6b-v3-F16.gguf";
    model_type = "tdt";
  };
}
