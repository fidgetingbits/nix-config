# Personal tokens with secretspec

`fidgetingbits.secretspec.enable` (home-manager) installs
[secretspec](https://secretspec.dev) and a user-wide provider alias,
`personal`, backed by `sops/personal-tokens.yaml` in the nix-secrets checkout.
That file is encrypted only to the YubiKeys, so a token is decrypted when a
command asks for it, after a touch, and only that command gets it.

## Setting it up

1. In nix-secrets, add a creation rule for the file with only the YubiKey
   anchors, above any rule that would also match it:

   ```yaml
   - path_regex: ^sops/personal-tokens\.yaml$
     key_groups:
       - age:
           - *yk_dark
           - *yk_drzt
   ```

2. Create the file and add tokens as top-level keys (secretspec refs only
   reach top-level keys):

   ```sh
   cd ../nix-secrets
   sops edit sops/personal-tokens.yaml   # gitlab: glpat-...
   ```

   The file is not a host secret, so no host config reads it.

## Using it in a project

```toml
# secretspec.toml
[project]
name = "work-tools"
revision = "1.0"

[profiles.default]
GITLAB_TOKEN = { description = "GitLab API token", ref = { item = "gitlab" }, providers = ["personal"] }
```

- `secretspec run -- glab api user` runs the command with `GITLAB_TOKEN` set.
- `secretspec set GITLAB_TOKEN` replaces the value in the sops file.
- `secretspec check` lists what's missing.

Every access is logged to `~/.local/state/secretspec/audit.log`, with the
reason and whether an agent asked.

## Commands outside a project

`secretspec.tools.<name>` puts a wrapper for `<name>` on PATH that runs the
real command through secretspec, from any directory, with only the variables
listed for it:

```nix
secretspec.tools.gh = {
  package = pkgs.gh;
  env.GH_TOKEN = "github";
};
```

Each run asks for a YubiKey touch.

## Work tokens

Work tokens go in their own file, e.g. `sops/work-tokens.yaml` with its own
creation rule, added as a second provider. A wrapper picks it with
`provider`, and `command` lets a second wrapper run the same program:

```nix
secretspec = {
  extraProviders.work = "${config.home.homeDirectory}/dev/nix/config/nix-secrets/sops/work-tokens.yaml";
  tools.glab-work = {
    package = pkgs.glab;
    command = "glab";
    provider = "work";
    env.GITLAB_TOKEN = "gitlab";
  };
};
```
