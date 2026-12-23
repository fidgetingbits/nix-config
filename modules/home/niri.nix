{
  config,
  lib,
  pkgs,
  osConfig,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.niri;
  monitors = osConfig.${namespace}.monitors or { };
  resolveOutput = output: if monitors ? ${output} then monitors.${output}.criteria else output;

  resolvedRules =
    cfg.windowPlacementRules
    |> map (rule: {
      inherit (rule) appId title workspace;
      output = resolveOutput rule.output;
    });

  rulesFile = (pkgs.formats.json { }).generate "niri-window-rules.json" resolvedRules;

  applyWindowRulesPackage =
    pkgs.writers.writePython3Bin "niri-apply-window-rules"
      {
        flakeIgnore = [ "E501" ];
      }
      ''
        import glob
        import json
        import os
        import re
        import socket
        import subprocess
        import sys
        import time

        NIRI_BIN = "${lib.getExe pkgs.unstable.niri}"
        RULES_PATH = "${rulesFile}"


        def find_niri_socket():
            sock = os.environ.get("NIRI_SOCKET")
            if sock and os.path.exists(sock):
                return sock

            runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
            wayland_display = os.environ.get("WAYLAND_DISPLAY")
            patterns = []
            if wayland_display:
                patterns.append(os.path.join(runtime_dir, f"niri.{wayland_display}.*.sock"))
            patterns.append(os.path.join(runtime_dir, "niri.*.sock"))

            for pattern in patterns:
                matches = sorted(glob.glob(pattern))
                if matches:
                    return matches[0]
            return None


        def niri_msg_json(sock_path, *args):
            env = os.environ.copy()
            env["NIRI_SOCKET"] = sock_path
            result = subprocess.run(
                [NIRI_BIN, "msg", "--json", *args],
                check=True,
                capture_output=True,
                text=True,
                env=env,
            )
            return json.loads(result.stdout)


        def niri_ipc(sock_path, payload):
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conn:
                conn.settimeout(5.0)
                conn.connect(sock_path)
                conn.sendall((json.dumps(payload) + "\n").encode("utf-8"))
                with conn.makefile("r", encoding="utf-8") as reader:
                    line = reader.readline()
            return json.loads(line) if line else {}


        def move_window_to_workspace_name(sock_path, win_id, workspace_name):
            env = os.environ.copy()
            env["NIRI_SOCKET"] = sock_path
            subprocess.run(
                [
                    NIRI_BIN,
                    "msg",
                    "action",
                    "move-window-to-workspace",
                    "--window-id",
                    str(win_id),
                    "--focus",
                    "false",
                    workspace_name,
                ],
                check=True,
                env=env,
            )


        def move_window_to_workspace_id(sock_path, win_id, workspace_id):
            response = niri_ipc(
                sock_path,
                {
                    "Action": {
                        "MoveWindowToWorkspace": {
                            "window_id": win_id,
                            "reference": {"Id": workspace_id},
                            "focus": False,
                        }
                    }
                },
            )
            if "Err" in response:
                raise RuntimeError(response["Err"])


        def enabled_output_map(outputs):
            mapping = {}
            for connector, info in outputs.items():
                if info.get("logical") is None:
                    continue
                mapping[connector] = connector
                make = info.get("make") or "Unknown"
                model = info.get("model") or "Unknown"
                serial = info.get("serial") or "Unknown"
                mapping[f"{make} {model} {serial}"] = connector
            return mapping


        def match_rule(window, rules):
            app_id = window.get("app_id") or ""
            title = window.get("title") or ""
            for rule in rules:
                if rule["appId"] is not None and re.search(rule["appId"], app_id) is None:
                    continue
                if rule["title"] is not None and re.search(rule["title"], title) is None:
                    continue
                return rule
            return None


        def main():
            with open(RULES_PATH, "r", encoding="utf-8") as handle:
                rules = json.load(handle)

            if not rules:
                return 0

            sock_path = find_niri_socket()
            if not sock_path:
                print("niri-apply-window-rules: NIRI_SOCKET not found", file=sys.stderr)
                return 1

            # Allow Niri to finish updating outputs and workspaces after kanshi commits.
            time.sleep(0.3)

            outputs = {}
            enabled = {}
            for _ in range(10):
                outputs = niri_msg_json(sock_path, "outputs")
                enabled = enabled_output_map(outputs)
                if enabled:
                    break
                time.sleep(0.15)

            if not enabled:
                print("niri-apply-window-rules: no enabled outputs found", file=sys.stderr)
                return 0

            workspaces = niri_msg_json(sock_path, "workspaces")
            windows = niri_msg_json(sock_path, "windows")

            ws_by_id = {ws["id"]: ws for ws in workspaces}
            active_ws_by_output = {}
            for ws in sorted(workspaces, key=lambda item: item.get("idx", 0)):
                out = ws.get("output")
                if not out:
                    continue
                if ws.get("is_active") or out not in active_ws_by_output:
                    active_ws_by_output[out] = ws

            for window in windows:
                win_id = window.get("id")
                ws_id = window.get("workspace_id")
                if win_id is None or ws_id is None:
                    continue

                rule = match_rule(window, rules)
                if rule is None:
                    continue

                target_connector = enabled.get(rule["output"])
                if target_connector is None:
                    continue

                current_ws = ws_by_id.get(ws_id)
                target_ws_name = rule["workspace"]

                try:
                    if target_ws_name is not None:
                        if current_ws and current_ws.get("name") == target_ws_name:
                            continue
                        move_window_to_workspace_name(sock_path, win_id, target_ws_name)
                    else:
                        if current_ws and current_ws.get("output") == target_connector:
                            continue
                        target_ws = active_ws_by_output.get(target_connector)
                        if target_ws is None:
                            continue
                        if target_ws.get("name"):
                            move_window_to_workspace_name(sock_path, win_id, target_ws["name"])
                        else:
                            move_window_to_workspace_id(sock_path, win_id, target_ws["id"])
                except Exception as err:
                    print(
                        f"niri-apply-window-rules: failed to move window {win_id}: {err}",
                        file=sys.stderr,
                    )

            return 0


        if __name__ == "__main__":
            sys.exit(main())
      '';
in
{
  options.${namespace}.niri = {
    windowPlacementRules = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            appId = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Regex matched against window app_id.";
              example = "^firefox$";
            };
            title = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Regex matched against window title.";
              example = ".*Slack.*";
            };
            output = lib.mkOption {
              type = lib.types.str;
              description = "Monitor key in osConfig.${namespace}.monitors or raw Niri output string.";
              example = "dualup-left";
            };
            workspace = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Optional named workspace on the target output.";
            };
          };
        }
      );
      default = [ ];
      description = "Ordered window placement rules (first match wins). Used for Niri open-on-output rules and kanshi profile exec.";
    };

    extraConfig = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = "Extra KDL appended to Niri config.kdl.";
    };

    applyWindowRulesPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      internal = true;
      default = applyWindowRulesPackage;
      description = "Generated script that moves open Niri windows according to windowPlacementRules.";
    };
  };
}
