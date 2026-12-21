{
  namespace,
  ...
}:
{
  imports = [
    ./common/workstation.nix
  ];

  ${namespace} = {
    llm = {
      # FIXME: Setup the actual llama-swap
      providerHosts = [ "twig" ];
      defaultProvider = "twig";
    };
    atuin = {
      enable = true;
      sync.enable = false;
    };
  };
}
