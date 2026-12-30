# Remote LUKS unlock

# NOTE: Kept in nix-secrets sops/luks.yaml, encrypted to the YubiKeys only

# Store HOST's LUKS passphrase for `just unlock`
[group("secrets")]
luks-passphrase HOST:
    NIX_SECRETS_DIR=${NIX_SECRETS_DIR:-../nix-secrets} {{ nix_config_dir }}/scripts/luks-unlock.sh store {{ HOST }}

# Unlock HOST's disk over ssh with the YubiKey, waiting for it to reach the prompt
[group("admin")]
unlock HOST:
    NIX_SECRETS_DIR=${NIX_SECRETS_DIR:-../nix-secrets} {{ nix_config_dir }}/scripts/luks-unlock.sh unlock {{ HOST }}
