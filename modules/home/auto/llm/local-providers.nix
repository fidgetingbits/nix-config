# Generate local llm provider lists
{
  config,
  osConfig,
  lib,
  namespace,
  outputs,
  ...
}:
let
  cfg = config.${namespace}.llm;

  providerSubmodule = lib.types.submodule {
    options = {
      provider = lib.mkOption {
        type = lib.types.str;
        description = "Provider/host identifier";
      };
      api_base = lib.mkOption {
        type = lib.types.str;
        description = "Base API URL endpoint";
      };
      api_key = lib.mkOption {
        type = lib.types.str;
        default = "foo";
        description = "API Key or dummy string";
      };
      models = lib.mkOption {
        type = lib.types.listOf (
          lib.types.submodule {
            options = {
              id = lib.mkOption { type = lib.types.str; };
              name = lib.mkOption { type = lib.types.str; };
            };
          }
        );
        default = [ ];
        description = "Models provided by provider";
      };
    };
  };

  net = osConfig.hostSpec.networking;
  port = net.ports.tcp.llama-swap;
  olanHosts = net.subnets.o-lan.hosts;
  mkProvider =
    host:
    if host == osConfig.networking.hostName then
      {
        name = host;
        host = "127.0.0.1";
        inherit port;
      }
    else
      {
        name = host;
        host = olanHosts.${host}.ip;
        url = "llm.${host}.${osConfig.hostSpec.domain}";
        inherit port;
      };

  # Read llama-swap config from inputs and return a list with 1 provider submodule attrset
  genLocalModels =
    {
      name,
      host,
      port,
      url ? null,
      ...
    }:
    let
      mkModel = id: name: { inherit id name; };
      baseUrl = if url != null then "https://${url}" else "http://${host}:${toString port}";
      rawModels =
        # We may use local models that don't come from our own llama-swap instance, so
        # handle that
        if outputs.nixosConfigurations ? ${name} then
          outputs.nixosConfigurations.${name}.config.services.llama-swap.settings.models or { }
        else
          { };
    in
    [
      {
        provider = name;
        api_base = "${baseUrl}/v1";
        api_key = "foo";
        models = lib.mapAttrsToList (k: v: mkModel k k) rawModels;
      }
    ];
in
{
  # FIXME: We should assert that the model exists in the models array for the defaultProvider
  options.${namespace}.llm =
    let
      inherit (config.${namespace}.llm) defaultProvider;
      # The default model is the "heavy" matrix entry of the default
      # provider host's llama-swap.
      providerConfig = outputs.nixosConfigurations.${defaultProvider}.config;
      # Placeholder when the provider host doesn't run llama-swap yet
      # so everything still evaluates.
      defaultModels =
        if providerConfig.services.llama-swap.enable then
          providerConfig.services.llama-swap.settings.matrix.vars
        else
          { heavy = "unconfigured"; };
    in
    {
      defaultModel = lib.mkOption {
        type = lib.types.str;
        default = defaultModels.heavy;
        example = "foo";
        description = "The default model to use in cli tools (ie: llm, fabric). See llama-swap for list";
      };

      defaultProvider = lib.mkOption {
        type = lib.types.str;
        default = "oedo";
        example = "foo";
        description = "The default host running llama-swap to use the model on";
      };
      providerHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        # The llama-swap hosts on o-lan
        default = [
          "oedo"
          "ossa"
        ];
        example = [ "twig" ];
        description = ''
          Host names of llama-swap providers. This host itself is reached on
          127.0.0.1; every other one must be in hostSpec.networking.subnets.o-lan.hosts.
        '';
      };
      providers = lib.mkOption {
        type = lib.types.listOf (
          lib.types.submodule {
            options = {
              name = lib.mkOption { type = lib.types.str; };
              host = lib.mkOption { type = lib.types.str; };
              port = lib.mkOption { type = lib.types.port; };
              url = lib.mkOption {
                # Used for fabric
                type = lib.types.nullOr lib.types.str;
                default = null;
              };
            };
          }
        );
        # One entry per host in providerHosts. Use providerHosts to pick hosts;
        # set this directly only for providers that aren't nixosConfigurations
        # (e.g. the microvms' wireguard addresses).
        default = map mkProvider cfg.providerHosts;
        defaultText = lib.literalExpression "map mkProvider config.${namespace}.llm.providerHosts";
        description = "List of local llama-swap providers to track";
      };

      providerModels = lib.mkOption {
        type = lib.types.listOf providerSubmodule;
        default = lib.concatMap genLocalModels cfg.providers;
        internal = true;
        visible = false;
        readOnly = true;
        description = "Internal list of LLM models aggregated from local providers";
      };
    };

  config.warnings =
    let
      used =
        lib.attrByPath [ "llm" "fabric" "enable" ] false config.${namespace}
        || lib.attrByPath [ "programs" "llm" "enable" ] false config.${namespace};
    in
    lib.optional (used && cfg.defaultModel == "unconfigured") ''
      ${namespace}.llm: no LLM provider is configured for ${config.home.username}. The default
      provider "${cfg.defaultProvider}" doesn't run llama-swap, so llm.defaultModel is the
      "unconfigured" placeholder and tools like fabric/llm won't work. Enable
      services.llama-swap on ${cfg.defaultProvider}, or set llm.defaultProvider/llm.defaultModel.
    '';
}
