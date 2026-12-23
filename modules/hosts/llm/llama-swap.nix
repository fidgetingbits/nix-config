# WARNING: This is tweaked for AMD AI chipsets atm, so won't work on other systems
{
  inputs,
  pkgs,
  lib,
  config,
  namespace,
  ...
}:
let

  inherit (config.networking) hostName;
  isHalo = hostName == "oedo";
  cfg = config.${namespace}.services.llama-swap;
  time = lib.custom.time;

  # Explicit downloads, used by gufo or explicit model path entries
  modelsPath = "/var/lib/llm/models";
  # Auto-downloads via huggingface
  cachePath = "/var/cache/private/llama-swap";

  net = config.hostSpec.networking;
  olan = net.subnets.o-lan;
  inherit (net) ports;
  llamaSwapPort = toString ports.tcp.llama-swap;

  # --cors-origins domains until I switch to reverse proxy
  origins = [
    "http://localhost:${llamaSwapPort}"
    "http://127.0.0.1:${llamaSwapPort}"
    "http://${hostName}.${config.hostSpec.domain}:${llamaSwapPort}"
    "http://${hostName}:${llamaSwapPort}"
    "http://${olan.hosts.${hostName}.ip}:${llamaSwapPort}"
  ];

  pu = config.users.users.${config.hostSpec.primaryUsername};
  user = pu.name;
  inherit (pu) group;
  persistFolder = config.hostSpec.persistFolder;

  # Gufo setup for Strix Halo (oedo)
  gufoFlake = lib.optionalAttrs isHalo inputs.gufo;
  gufo = lib.optionalAttrs isHalo gufoFlake.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # Standard llama-cpp build for non-halo hosts
  llama-cpp =
    let
      amdSettings = {
        rocmSupport = config.hostSpec.useRocm;
        vulkanSupport = !config.hostSpec.useRocm;
        # Enable BLAS for optimized CPU layer performance (OpenBLAS)
        # This is crucial for models using split-mode or CPU offloading
        blasSupport = true;
        cudaSupport = false;
        rocmGpuTargets = [ config.hostSpec.rocmTarget ];
      };
      nvidiaSettings = {
        cudaSupport = true;
      };
      overrideSettings = if config.hostSpec.isAMDGpu then amdSettings else nvidiaSettings;
      amdCmakeFlags = [
        "-DGGML_HIP_NO_VMM=ON"
      ]
      ++ lib.optionals (!isHalo) [
        # This is buggy on 1151 apparently, so disabled for now
        # https://github.com/ggml-org/llama.cpp/issues/24437
        "-DGGML_HIP_ROCWMMA_FATTN=ON"
        "-DCMAKE_HIP_FLAGS=-I${pkgs.rocmPackages.rocwmma}/include"
      ];
      nvidiaCmakeFlags = [ ];
      extraCmakeFlags = if config.hostSpec.isAMDGpu then amdCmakeFlags else nvidiaCmakeFlags;
    in
    (pkgs.unstable.llama-cpp.override overrideSettings).overrideAttrs (oldAttrs: rec {
      cmakeFlags =
        (oldAttrs.cmakeFlags or [ ])
        ++ [
          # NOTE: This apparently makes builds non-deterministic
          "-DGGML_NATIVE=ON"
        ]
        ++ extraCmakeFlags;

      # Disable Nix's NIX_ENFORCE_NO_NATIVE which strips -march=native flags
      # See: https://github.com/NixOS/nixpkgs/issues/357736
      # See: https://github.com/NixOS/nixpkgs/pull/377484 (intentionally contradicts this)
      preConfigure = ''
        export NIX_ENFORCE_NO_NATIVE=0
        ${oldAttrs.preConfigure or ""}
      '';
    });

  llama-server = lib.getExe' llama-cpp "llama-server";

  # Check unsloth "Best Practices" section to find these
  qwenSampling = [
    "--temp 0.6"
    "--top-p 0.95"
    "--top-k 20"
    "--min-p 0.00"
  ];
  gemmaSampling = [
    "--temp 1.0"
    "--top-p 0.95"
    "--top-k 64"
    "--min-p 0.01"
  ];
  # ??
  ornithSampling = qwenSampling;
  # Scale context from 128k to 256k
  ornithRope = [
    "--rope-scaling yarn"
    "--rope-scale 2"
  ];

  # KV dtype convention: q8 weights keep q8_0/q8_0 (max-context memory saving);
  # q4/q6 weights use f16/f16 (f16 avoids the severe long-context slowdown that
  # quantized V cache causes on gfx1151).
  mkModel =
    {
      hf,
      kv,
      ctx ? 262144,
      sampling ? qwenSampling,
      mtp ? false,
      thinking ? true,
      embedding ? false,
      alias ? "",
      extra ? null,
    }:
    {
      aliases = lib.optional ((lib.stringLength alias) != 0) alias;
      # -m is local gguf file
      cmd = lib.concatStringsSep "\n" (
        [
          llama-server
          "-hf ${hf}" # Download direct from huggingface
          "--port \${PORT}"
          "--ctx-size ${toString ctx}"
          "--batch-size 4096"
          "--ubatch-size 2048"
          "--cache-reuse 256"
          "-ngl 999"
          "-fa on"
          "--cache-type-k ${kv}"
          "--cache-type-v ${kv}"
          "--load-mode none" # Don't mmap as model might be larger than RAM
          "--cors-origins ${lib.concatStringsSep "," origins}"
        ]
        ++ sampling
        ++ [
          "--repeat-penalty 1.05" # Helps prevent infinite loops
          "--jinja"
          "--metrics"
          "--slots"
        ]
        ++ lib.optionals mtp [
          "--spec-type draft-mtp"
          "--spec-draft-n-max 2"
        ]
        ++ lib.optionals thinking [
          "--chat-template-kwargs '{\"preserve_thinking\":true}'"
        ]
        ++ lib.optionals embedding [
          "--embedding"
        ]
        ++ lib.optionals (extra != null) extra
      );
    };

  # Gufo-backed model builder for Strix Halo
  mkGufoModel =
    {
      modelPath,
      servedModelName,
      ctx ? 262144,
      think ? "on",
      alias ? "",
      extraAttrs ? { },
    }:
    {
      aliases = lib.optional ((lib.stringLength alias) != 0) alias;
      cmd = gufoFlake.lib.${pkgs.stdenv.hostPlatform.system}.mkGufoServe (
        {
          inherit gufo;
          host = "127.0.0.1";
          port = "\${PORT}";
          sessions = 1;
          model = modelPath;
          inherit servedModelName;
          context = ctx;
          inherit think;
          reasoningEffort = "low"; # FIXME:
          preserveThinking = "on";
          cacheDisk = cachePath;
          cacheDiskBytes = 8589934592;
          cacheDiskStagingBytes = 8589934592;
          extraArgs = [
            "--log-progress"
          ];
        }
        // extraAttrs
      );
    };

  # Strix Halo box has more available ram for f16 kv cache,
  # but stick to q8 on Strix Point. Need to test how much
  # this actually matters in practice
  genKV = if isHalo then "f16" else "q8_0";

  # light: tab completion / title generation
  # heavy: everything else
  defaultHostModels = {
    oedo = {
      feather = "Qwen 2.5 Coder 1.5B (Ultra Light)";
      light = "Qwen 2.5 Coder 7B (Light)";
      heavy = "Qwen 3.8 27B (Heavy)"; # gufo only
    };
    ossa = {
      feather = "Qwen 2.5 Coder 1.5B (Ultra Light)";
      light = "Qwen 2.5 Coder 7B (Light)";
      heavy = "Qwen 3.6 General 27B (Heavy)"; # FIXME: filler
    };
    oppo = {
      feather = "";
      light = "";
      heavy = "Strata Qwen IQ2_XS"; # FIXME: Won't be IQ2 long run
    };
    ooze = {
      feather = "Nomic Embeddings";
      light = "Qwen 2.5 Coder 7B (Light)";
      heavy = "Qwen 3.6 General 27B (Heavy)"; # FIXME: filler
    };
  };

  # easier reference when working on models for different systems.
  # IMPORTANT: These names are mirrored in neovim for minuet/codecompanion. If
  # you change the naming scheme update. See lua/llms.lua
  # FIXME: We need to build out the list of models for the halo
  models =
    if isHalo then
      # gufo options: https://github.com/gufo-org/gufo/blob/main/docs/CLI.md
      {
        "Qwen 3.8 27B (Heavy)" = mkGufoModel {
          modelPath = "${modelsPath}/Qwen3.8-27B-UD-Q5_K_XL.gguf";
          servedModelName = "Qwen 3.8 27B (Heavy)";
          alias = "qwen3.8:27b";
          extraAttrs = {
            # mtpModel = "${modelsPath}/MTP/mtp-Qwen3.8-27B-Q4_0.gguf";
            speculative = "dflash2";
            dflashModel = "${modelsPath}/Qwen3.8-27B-DFlash2-Q4_K_M.gguf";
          };
        };

        # FIXME: Deduplicate this
        "Qwen 2.5 Coder 7B (Light)" = mkModel {
          hf = "unsloth/Qwen2.5-Coder-7B-Instruct-128K-GGUF";
          ctx = 32768;
          kv = "q8_0";
          sampling = qwenSampling;
          alias = "qwen2.5:coder-7b";
        };

        # FIXME: Since this gets duplicated elsewhere, we should abstract it
        "Qwen 2.5 Coder 1.5B (Ultra Light)" = mkModel {
          hf = "unsloth/Qwen2.5-Coder-1.5B-Instruct-GGUF:Q8_0";
          ctx = 4096;
          kv = "f16";
          sampling = qwenSampling;
          alias = "qwen2.5:coder-1.5b-q8";
        };
      }
    #    else if hostName == "oppo" then
    #      {
    #        ##
    #        # STRATA
    #        ##
    #
    #        "Strata Qwen IQ2_XS" = mkStrataModel {
    #          family = "qwen";
    #          model = "IQ2_XS";
    #          ctx = 32768;
    #          alias = "strata-qwen:iq2_xs";
    #        };
    #      }
    else
      # Regular (non-strix-halo) models
      {
        ##
        # QWEN
        ##

        # strix halo: pp 71.79 t/s, tg 58.24 t/s
        # strix point: pp 36.59 t/s, tg 20.18 t/s
        "Qwen 3.6 Coder 30B (Light)" = mkModel {
          hf = "unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF:UD-Q6_K_XL";
          kv = "f16";
          sampling = [
            "--temp 0.7"
            "--top-p 0.95"
            "--top-k 20"
          ];
          thinking = false;
          alias = "qwen3.6:coder-30b-a3b-q6";
        };

        # FIXME: candidate for deletion in favor of ornith 1.5 35b
        # strix halo: pp 73.48 t/s, tg 68.41 t/s
        # strix point: pp 41.37 t/s, tg 18.67 t/s
        "Qwen 3.6 General 35B Q4 (Light)" = mkModel {
          hf = "unsloth/Qwen3.6-35B-A3B-MTP-GGUF:UD-Q4_K_XL";
          kv = genKV;
          mtp = true;
          alias = "qwen3.6:35b-a3b-mtp-q4";
        };

        # FIXME: candidate for deletion in favor of ornith 1.5 35b
        # strix halo: pp 71.48 t/s, tg 59.11 t/s
        # strix point:
        "Qwen 3.6 General 35B Q8 (Light)" = mkModel {
          hf = "unsloth/Qwen3.6-35B-A3B-MTP-GGUF:UD-Q8_K_XL";
          kv = "q8_0";
          mtp = true;
          alias = "qwen3.6:35b-a3b-mtp-q8";
        };

        # strix halo: pp 40.73 t/s, tg 19.73 t/s
        # strix point:
        "Qwen 3.6 General 27B (Heavy)" = mkModel {
          hf = "unsloth/Qwen3.6-27B-MTP-GGUF:UD-Q4_K_XL";
          kv = genKV;
          mtp = true;
          alias = "qwen3.6:27b-mtp-q4";
        };

        "Qwen 2.5 Coder 7B (Light)" = mkModel {
          hf = "unsloth/Qwen2.5-Coder-7B-Instruct-128K-GGUF";
          ctx = 32768;
          kv = "q8_0";
          sampling = qwenSampling;
          alias = "qwen2.5:coder-7b-q8";
        };

        "Qwen 2.5 Coder 14B (Light)" = mkModel {
          hf = "unsloth/Qwen2.5-Coder-14B-Instruct-128K-GGUF";
          ctx = 32768;
          kv = "q8_0";
          sampling = qwenSampling;
          alias = "qwen2.5:coder-14b-q8";
        };

        # strix halo: pp 695.34 t/s, tg 106.98 t/s
        # strix point: pp 379.23 t/s, tg 36.51 t/s
        "Qwen 2.5 Coder 1.5B (Ultra Light)" = mkModel {
          hf = "unsloth/Qwen2.5-Coder-1.5B-Instruct-GGUF:Q8_0";
          ctx = 4096;
          kv = "f16";
          sampling = qwenSampling;
          alias = "qwen2.5:coder-1.5b";
        };

        ##
        # GEMMA
        ##

        # strix halo: pp 96.89 t/s, tg 42.02 t/s
        # strix point: pp 43.88 t/s, tg 14.73 t/s
        "Gemma 4 26B (Light)" = mkModel {
          hf = "unsloth/gemma-4-26B-A4B-it-GGUF:UD-Q6_K_XL";
          kv = "f16";
          ctx = 200000;
          sampling = gemmaSampling;
          thinking = false;
          alias = "gemma-4:26b-a4b-q6";
        };

        # strix halo: pp 57.31 t/s, tg 7.41 t/s
        "Gemma 4 31B (Super Heavy)" = mkModel {
          hf = "unsloth/gemma-4-31B-it-GGUF:UD-Q6_K_XL";
          kv = "f16";
          ctx = 200000;
          sampling = gemmaSampling;
          thinking = false;
          alias = "gemma-4:31b-q6";
        };

        ##
        # ORNITH
        #

        # 2026-08-31
        # strix halo: pp 110.01 t/s tg 57.38 t/s
        # strix point:
        "Ornith 1.5-35b-a3b" = mkModel {
          hf = "ornith-ai/Ornith-1.5-35B-A3B-GGUF:Q5_K_M";
          kv = "f16";
          ctx = 200000;
          sampling = ornithSampling;
          mtp = true;
          alias = "ornith-1.5:35b-a3b";
          extra = ornithRope;
        };

        # 2026-08-31
        # strix halo: pp 52.18 t/s tg 12.00 t/s
        # strix point:
        "Ornith 1.5-9b" = mkModel {
          hf = "ornith-ai/Ornith-1.5-9B-GGUF:BF16";
          kv = "f16";
          sampling = ornithSampling;
          mtp = true;
          alias = "ornith-1.5:9b";
          extra = ornithRope;
        };

        ##
        # Other
        ##

        # This is used by hister for semantic search
        "Nomic Embeddings" = mkModel {
          hf = "nomic-ai/nomic-embed-text-v1.5-GGUF:F16";
          kv = "f16";
          ctx = 8192;
          sampling = [ ];
          thinking = false;
          embedding = true;
          alias = "nomic-embed-text";
        };

        # Testing for meeting summarization
        # FIXME: Double check params
        # NOTE: This will fit on strix halo only I think
        "Llama 3.3 70B Instruct Q4 (Heavy)" = mkModel {
          hf = "unsloth/Llama-3.3-70B-Instruct-GGUF:UD-Q4_K_XL";
          kv = "q8_0";
          ctx = 32768;
          sampling = [
            "--temp 0.6"
            "--top-p 0.9"
          ];
          thinking = false;
          alias = "llama-3.3:70b-q4";
        };
      };

in
{
  options = {
    ${namespace}.services.llama-swap = {
      enable = lib.mkEnableOption "Enable llama-swap";
      withStrata = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable strata server and models ";
      };
      withGufo = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable gufo server and models ";
      };

      ttl = lib.mkOption {
        type = lib.types.int;
        default = 0; # Persist
        description = "How long to wait before auto-unloading model from VRAM";
      };

      # FIXME: Add a check that the entries are inside cfg.hosts?
      # FIXME: Note for microvms you need to add them manually elsewhere for now because of interface
      allowedHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "foo" ];
        description = "List of host names that are allowed access to the llama service. Must have associated network entry";
      };
      hosts = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        # FIXME: Give an example of what this attrSet layout is or create a type
        default = config.hostSpec.networking.subnets.o-lan.hosts;
        description = "Attribute set of hosts used to lookup allowedHosts";
      };
      models = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "all" ];
        description = "Set of models you want to enable from the following (or \"all\" for everything): ${lib.concatStringsSep ", " (lib.attrNames models)}";
      };
      defaultModels = lib.mkOption {
        type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
        # This is an internal only
        default = defaultHostModels;
        internal = true;
        description = "Default models for use on this service. Referenced by other client tools (librechat, neovim, etc)";
      };

      preload = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "List of models to preload on startup";
      };

    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      systemd.tmpfiles.rules = [
        # Format: Type Path Mode UID GID Age Argument
        "d /var/lib/llm/ 0755 ${user} ${group} - -"
        "d /var/lib/llm/models 0755 ${user} ${group} - -"
      ];
      environment.systemPackages = [ llama-cpp ] ++ lib.optionals isHalo [ gufo ];

      # Good example of settings here:
      # yaml-based settings
      # https://github.com/basnijholt/dotfiles/blob/main/configs/nixos/hosts/pc/ai.nix
      # nix-based settings
      # https://github.com/skissue/dotfiles/blob/main/hosts/windstorm/llama-swap.nix
      services.llama-swap = {
        enable = true;
        listenAddress = "0.0.0.0";
        openFirewall = false; # Use granularFirewall or manual set microvm rules
        port = ports.tcp.llama-swap;

        settings = {
          # Pre-download larger models and use -m if you don't want massive stalls
          # high health check timeout prevents it dying mid-download
          healthCheckTimeout = time.minutes 60;
          globalTTL = cfg.ttl;

          models =
            if lib.elem "all" cfg.models then models else lib.filterAttrs (n: v: lib.elem n cfg.models) models;

          hooks.on_startup.preload = cfg.preload;

          # Define which models can be co-resident in memory
          # https://github.com/mostlygeek/llama-swap/issues/643
          matrix =
            let
              entries = lib.filterAttrs (n: v: v != "") defaultHostModels.${hostName};
            in
            rec {
              vars =
                entries
                |> lib.attrNames
                |> map (key: {
                  "${key}" = entries.${key};
                })
                |> lib.mergeAttrsList;
              sets = {
                standard = lib.concatStringsSep " & " (lib.attrNames entries);
              };
            };
        };
      };

      # When using -hf for models, it will auto-download from HuggingFace to this cache path
      systemd.services.llama-swap = {
        environment = {
          "LLAMA_CACHE" = lib.mkForce cachePath;
          "HF_HOME" = modelsPath;
        };

        # Some settings from https://github.com/blazed/cake/blob/ee606c/profiles/ai.nix#L256
        serviceConfig = {
          LimitMEMLOCK = "infinity";
          CacheDirectory = "llama-swap";
          # The upstream module sets ProcSubset = "pid", which hides /proc/meminfo, /proc/stat
          # and /proc/loadavg - the performance monitor's gopsutil reads need them. Relax it so
          # system CPU/RAM/load metrics work (other processes stay hidden via ProtectProc).
          # Fixes '[ERROR] failed to read sys stats: couldn't read /proc/meminfo:' spam
          ProcSubset = lib.mkForce "all";
          Environment = [
            # rocm-smi (GPU backend for the performance monitor) is appended to PATH.
            "PATH=/run/current-system/sw/bin:${pkgs.rocmPackages.rocm-smi}/bin"
            "LD_LIBRARY_PATH=/run/opengl-driver/lib:/run/opengl-driver-32/lib"
            "XDG_CACHE_HOME=/var/cache"
            # Use hipBLASLt GEMMs when loadable (rocBLAS falls back silently otherwise).
            # FIXME: Investigate this
            "ROCBLAS_USE_HIPBLASLT=1"
          ]
          ++
            # Framework 16 - Strix Point gfx1150
            lib.optionals (hostName == "ossa") [
              # Avoid the buggy System Direct Memory Access (SDMA) copy path on unified memory.
              "HSA_ENABLE_SDMA=0"
              # Let ROCm allocate from the full unified-memory/GTT pool on this APU.
              "GGML_CUDA_ENABLE_UNIFIED_MEMORY=1"
              # Strix Point (gfx1150) ROCm tuning:
              "HSA_OVERRIDE_GFX_VERSION=11.5.0"
            ]
          ++
            # Beelink GR9 - Strix Halo gfx1151
            # NOTE: Has 96gb dedicated to GPU set in bios, so no UMA
            lib.optionals (hostName == "oedo") [
              # Strix Halo (gfx1151) ROCm tuning:
              "HSA_OVERRIDE_GFX_VERSION=11.5.1"
              # FIXME: this is suggested from llm, investigate
              "GPU_MAX_HW_QUEUES=2"
            ]
          ++
            # 9070 XT - gfx1201
            lib.optionals (hostName == "oppo") [
              "HSA_OVERRIDE_GFX_VERSION=12.0.1"
            ];
        }
        // lib.optionalAttrs (hostName == "oppo") {
          RestrictNamespaces = lib.mkForce false; # when running strata
          CapabilityBoundingSet = "";
          AmbientCapabilities = "";
          #           CapabilityBoundingSet = [ "CAP_SYS_ADMIN" "CAP_SETUID" "CAP_SETGID" ];
          # AmbientCapabilities = [ "CAP_SYS_ADMIN" ];
          #SystemCallFilter = [ "@system-service" "~@privileged" ];
          SystemCallFilter = [
            "@system-service"
            "~@privileged"
            "capset"
            "personality"
          ];
          LockPersonality = lib.mkForce false;
          PrivateUsers = lib.mkForce false;
          PrivateMounts = lib.mkForce false;
          #       SystemCallArchitectures = "native";
        };
      };

      ${namespace} = {
        networking.granularFirewall = lib.optionalAttrs ((lib.length cfg.allowedHosts) != 0) (
          let
            hosts = lib.map (d: cfg.hosts.${d}) cfg.allowedHosts;
          in
          {
            enable = true;
            allowedRules = {
              llama-swap = {
                protocol = "tcp";
                ports = [ ports.tcp.llama-swap ];
                inherit hosts;
              };
            }
            # The same hosts may also use the llm.<domain> proxy below
            // lib.optionalAttrs config.${namespace}.services.nginx.enable {
              nginx = { inherit hosts; };
            };
          }
        );
        services.nginxProxy = {
          defaultAllowList = [
            olan.cidr
            olan.wg-subnet.hosts.ossa.ip
          ];
          services = [
            {
              subDomain = "llm";
              port = ports.tcp.llama-swap;
              ssl = false;
              extraLocationSettings = {
                extraConfig = ''
                  client_max_body_size 50000M;
                  proxy_read_timeout   600s;
                  proxy_send_timeout   600s;
                  send_timeout         600s;
                '';
              };
            }
          ];
        };
      };

      # NOTE: We setup https reverse proxy, but also leave plain HTTP enabled for some
      # hosts. This is mostly because I don't always want every VM to have access to
      # nginx
    })

    (lib.mkIf cfg.enable {
      environment = lib.optionalAttrs config.introdus.impermanence.enable {
        persistence.${persistFolder}.directories = [
          modelsPath
          {
            # DynamicUser requires /var/cache/private
            directory = cachePath;
            user = "nobody";
            group = "nogroup";
          }
        ];
      };
    })
  ];
}
