{
  pkgs,
  inputs,
  config,
  osConfig,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.dictation;
  defaultModels = osConfig.${namespace}.services.llama-swap.defaultModels;
  llamaSwapPort = osConfig.hostSpec.networking.ports.tcp.llama-swap;
  summaryEndpointPort = osConfig.hostSpec.networking.ports.tcp.voxtype-summary-api;
  meetingSummaryEndpoint =
    pkgs.writers.writePython3Bin "meeting-summary"
      { libraries = lib.attrValues { inherit (pkgs.python3Packages) flask requests; }; } # python
      ''
        from flask import Flask, request, jsonify
        import requests

        app = Flask(__name__)
        LLAMA_SWAP = "http://oedo.${osConfig.hostSpec.domain}:${toString llamaSwapPort}/v1/chat/completions"


        @app.route("/api/summarize", methods=["POST", "HEAD"])
        def summarize():
            if request.method == "HEAD":
                return "", 200
            data = request.get_json() or {}
            # Voxtype posts the raw transcript string or transcript object
            prompt_text = data.get("prompt", "")

            payload = {
                "model": "${defaultModels."oedo".heavy}",
                "messages": [
                    {"role": "user", "content": prompt_text}
                ],
                "temperature": 0.3
            }
            r = requests.post(LLAMA_SWAP, json=payload, timeout=120)
            summary_text = r.json()["choices"][0]["message"]["content"]

            # Return directly to Voxtype
            return jsonify({"summary": summary_text})


        if __name__ == "__main__":
            app.run(host="127.0.0.1", port=${toString summaryEndpointPort})
      '';

in
{
  options.${namespace}.dictation = {
    enable = lib.mkEnableOption "Add dictation tooling";
  };

  imports = [ inputs.voxtype.homeManagerModules.default ];

  config = lib.mkIf cfg.enable {
    programs = {
      voxtype = {
        enable = true;
        service.enable = true;

        # Only using this on AMD systems atm (NOTE: rocm crashes)
        package = inputs.voxtype.packages.${pkgs.stdenv.hostPlatform.system}.vulkan;
        # package = inputs.voxtype.packages.${pkgs.stdenv.hostPlatform.system}.onnx-migraphx;

        # FIXME: there is an alibaba model that does chinese/english, which we may want to situationally have?
        settings = {
          # We need onnx-migraphx for ml diaraization, but that means only parakeet gets GPU acceleration
          # NOTE: 1) You will have to run voxtype setup to download the model
          # NOTE: 2) The first run will compile a kernel, so will still seem slow
          engine = "parakeet";
          whisper = {
            model = "base.en";
            language = "en";
          };

          parakeet = {
            # English only: parakeet-unified-en-0.6b
            # Multi-language: parakeet-tdt-0.6b-v3
            # model = "parakeet-unified-en-0.6b";
            model = lib.mkDefault "parakeet-ultra-Q8_0.gguf";
            model_type = "tdt";
          };

          meeting = {
            enabled = true;
            summary = {
              backend = "remote";
              # Proxy through earlier meetingSummaryEndpoint server from earlier
              remote_endpoint = "http://localhost:${toString summaryEndpointPort}/api/summarize";
              remote_api_key = "foo";
            };
            diarization = {
              enabled = true;
              backend = "ml";
            };
          };

          output = {
            mode = "type";
            fallback_to_clipboard = true;

            notifications = {
              on_recording_start = true;
              on_recording_stop = true;
              on_transcription = false;
            };
          };
          text = {
            spoken_punctuation = true;
            replacements = {
              "Vox type" = "voxtype";
              "Neary" = "niri";
              "Entalia" = "noctalia";
              "Neo Vim" = "neovim";
              "pre shared" = "pre-shared";
              "wire guard" = "wireguard";
              "lama swap" = "llama-swap";
              "lamaswap" = "llama-swap";
              "omypy" = "oh-my-pi";
              "Natalia's" = "noctalia's";
              "intradice" = "introdus";
              "ubiquy" = "yubikey";
              "ommyzish" = "oh my zsh";
              "zish" = "zsh";
              "tail scale" = "tailscale";
              "tail scales" = "tailscale";
              "UFE" = "uefi";
              "mygraph" = "migraph";
              "sequelite" = "sqlite";
              "libg object" = "libgobject";
              "ld library path" = "LD_LIBRARY_PATH";
              "dl open" = "dlopen";
              "nextos" = "nixos";
              "systemd D" = "systemd";
              "ps-ef" = "ps -ef";
              "pgrp" = "pgrep";
              "luojit" = "luajit";
              "opencoed" = "opencode";
              "I priorly" = "temporarily";
              "I.O" = "io";
              "rows in past" = "rosenpass";
              "Rosen has" = "rosenpass";
              "sim link" = "symlink";
              "butterfs" = "btrfs";
              "intradis" = "introdus";
              "intradist" = "introdus";
              "lux" = "luks";
              "osa" = "ossa";
            };

          };
          # using noctalia plugin
          osd.enabled = false;
        };
      };
      zsh = {
        shellAliases = {
          "vml" = "voxtype meeting list";
          "vme" = "voxtype meeting export --speakers --metadata latest";
          "vms" = "voxtype meeting summarize latest";
        };
        initContent =
          lib.mkAfter # bash
            ''
              voxtype() {
                if [[ "$1 $2" == "meeting export" ]]; then
                  shift 2
                  command voxtype meeting export --speakers --metadata "$@"
                else
                  command voxtype "$@"
                fi
              }
            '';
      };
    };

    systemd.user.services.voxtype-summarize =
      lib.mkIf config.programs.voxtype.settings.meeting.enabled
        {
          Unit = {
            Description = "voxtype Meeting Summary API Service";
            After = [
              "graphical-session.target"
              "graphical-session-pre.target"
            ];
            PartOf = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            Type = "simple";
            ExecStart = lib.getExe meetingSummaryEndpoint;
            Restart = "always";
            RestartSec = 5;
          };
        };
  };
}
