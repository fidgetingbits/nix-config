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

  # Read llama-swap config from inputs and return a list with 1 provider submodule attrset
  genLocalModels =
    {
      name,
      host,
      port,
      ...
    }:
    let
      mkModel = id: name: { inherit id name; };
      rawModels =
        # We may use local models that don't come from our own llama-swap instance, so
        # handle that
        if outputs.nixosConfigurations ? ${name} then
          outputs.nixosConfigurations.${name}.config.services.llama-swap.settings.models
        else
          { };
    in
    [
      {
        provider = name;
        # FIXME: This could switch ot use URL now
        api_base = "http://${host}:${toString port}/v1";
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
      defaultModels =
        outputs.nixosConfigurations.${defaultProvider}.config.services.llama-swap.settings.matrix.vars;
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
        # The llama-swap hosts on o-lan
        default =
          map
            (host: {
              name = host;
              host = osConfig.hostSpec.networking.subnets.o-lan.hosts.${host}.ip;
              url = "llm.${host}.${osConfig.hostSpec.domain}";
              port = osConfig.hostSpec.networking.ports.tcp.llama-swap;
            })
            [
              "oedo"
              "ossa"
            ];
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
}
