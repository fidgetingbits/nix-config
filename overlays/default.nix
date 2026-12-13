{
  inputs,
  lib,
  secrets,
  ...
}:
let
  overlays = {
    # Add custom packages
    additions =
      final: prev:
      let
        system = final.stdenv.hostPlatform.system;
      in
      (
        prev.lib.packagesFromDirectoryRecursive {
          callPackage = prev.lib.callPackageWith final;
          directory = ../pkgs;
        }
        # Any nixpkgs PRs that aren't upstream yet
        // {
        }
      )
      # Other external inputs
      // {
        nix-sweep = inputs.nix-sweep.packages.${system}.default;
        pwndbg = inputs.pwndbg.packages.${system}.default;
        omp = inputs.omp-nix.packages.${system}.default;
      };

    linuxModifications =
      final: prev:
      {
        # FIXME: note why I overlayed this
        zsh-edit = prev.zsh-edit.overrideAttrs (oldAttrs: {
          src = prev.fetchFromGitHub {
            owner = "marlonrichert/";
            repo = "zsh-edit";
            rev = "113a0d53919c4866a1492574592eccafacdabe0b";
            sha256 = "sha256-l6qGSxj/lZ+jUaAFC2LYMwARwQpXmKdvii4jbVR1Kqo=";
          };
        });
        # FIXME: Prevent firefox recompile
        # For something like voxtype that _does_ use onnxruntime, don't we want rocm?
        # onnxruntime = prev.onnxruntime.override {
        #   rocmSupport = false;
        # };

        # FIXME: patch doesn't apply cleanly..
        # add --print-targets support, since it may be years until a release
        # gnumake = prev.gnumake.overrideAttrs (oldAttrs: {
        #   patches = [
        #     (builtins.fetchurl {
        #       url = "https://git.savannah.gnu.org/cgit/make.git/patch/?id=31036e648f4a92ae0cce215eb3d60a1311a09c60";
        #       sha256 = "sha256:1jb9arwzpr1qjan23xrggyhp6hppwyc0x8k3wjwvc1a4d9fc5a47";
        #     })
        #   ]
        #   ++ (oldAttrs.patches or [ ]);
        # });
        talon-unwrapped =
          let
            # Pull out the 0.4.0-411-g6d1e version part from
            # talon-linux-115-0.4.0-411-g6d1e.tar.xz in beta-url
            beta = secrets.talon-linux-beta;
            version = prev.lib.elemAt (prev.lib.match ".*talon-linux-[0-9]+-(.*).tar.xz" beta.url) 0;
          in
          prev.talon-unwrapped.overrideAttrs (oldAttrs: {
            inherit version;
            src = prev.fetchurl {
              inherit (beta) url sha256;
            };
          });
        neovim = final.unstable.neovim;
        neovide = final.unstable.neovide; # see pkgs/
        vimPlugins = final.unstable.vimPlugins;
        rocmPackages = final.unstable.rocmPackages;

        # anki is unstable when opening from systray, so use xwayland
        # ```
        # Qt warning: Failed to create popup. Ensure popup  QWidgetWindow(0x58989729bd60, name="CustomLabelClassWindow") has a transientParent set.
        # xdg_surface#32: error 3: must ack the initial configure before attaching buffer
        # Qt warning: The Wayland connection experienced a fatal error: Protocol error
        # ```
        anki = prev.anki.overrideAttrs (old: {
          postInstall = (old.postInstall or "") + ''
            wrapProgram $out/bin/anki \
              --set QT_QPA_PLATFORM xcb
          '';

          # FIXME: This broke recently (2026-10-30) probably because of cacert changes
          preHook = (old.preHook or "") + ''
            export SSL_CERT_FILE=${prev.cacert}/etc/ssl/certs/ca-bundle.crt
            export NIX_SSL_CERT_FILE=${prev.cacert}/etc/ssl/certs/ca-bundle.crt
          '';
        });
      };

    # Override unstable entries exposed via pkgs.unstable
    unstable-packages = final: _prev: {
      unstable = import inputs.nixpkgs-unstable {
        system = final.stdenv.hostPlatform.system;
        config.allowUnfree = true;
        overlays = [
        ];
      };
    };
  };
in
{
  # Exposed on its own for minimal/ISO hosts that don't want the full overlay
  unstable = overlays.unstable-packages;
  default =
    final: prev:
    lib.attrNames overlays
    |> map (name: (overlays.${name} final prev))
    # nixfmt hack
    |> lib.mergeAttrsList;
}
