# Input mirrors

Flake inputs can point at a mirror on our own Forgejo instead of upstream. A
mirror has two branches:

- `upstream` follows the real repo.
- `reviewed` is what `flake.nix` uses. It only moves forward to an upstream
  revision after a delay and a review.

Commits are never rewritten or merged, so a hash on `reviewed` is the same hash
as upstream. Carry patches in a real fork instead.

## Setup

1. In Forgejo, create an access token with read and write access to
   *repository* and *organization*.
2. Put it in nix-secrets as `tokens/forgejo` and expose it with sops-nix, or
   point `INPUT_MIRRORS_TOKEN_FILE` at a file that holds it. Only `add` uses it.
3. For reviews, set `ANTHROPIC_API_KEY`.

The API address comes from the `ssh://olan-forge/` rewrite in `/etc/gitconfig`.
Set `INPUT_MIRRORS_API` (`https://<host>/api/v1`) to override it.

## Adding an input

```bash
just mirror-add disko
```

This creates `input-mirrors/disko` on Forgejo, starts `reviewed` at the revision
this host has locked, records the upstream in `input-mirrors.json`, changes the
url in `flake.nix` and updates the lock. The input stays at the same revision.
Other hosts move to `reviewed` at their next `just update`, which can be older
than what they had locked.

The repo is created with Actions turned off, because Forgejo would otherwise run
upstream's `.github/workflows` on our runners.

Options go after the host: `just mirror-add nixvirt oedo --upstream
https://github.com/AshleyYakeley/NixVirt.git --rev <commit>` for an input whose
url isn't a git repo. For another flake, run `input-mirrors add <input> --flake
../neovim`. Don't do this in introdus, since other people's configs use it and
can't reach this Forgejo.

## Updating

```bash
just mirror-run          # all mirrors
just mirror-run disko    # one
just mirror-run disko --now   # skip the delay, still reviewed
```

A run does three things, which can also be run separately:

1. `input-mirrors sync` fetches upstream and records when it first saw the new
   tip. The delay (`cooldownDays`) counts from there, because commit dates can be
   set to anything. So run it regularly, daily if possible.
2. `input-mirrors review` sends each first-parent commit (one per merged PR) to
   the model and stores the verdicts. It doesn't touch Forgejo.
3. `input-mirrors promote` works out the range, delay and checks again, and moves
   `reviewed` if every commit was judged clean.

These always need a person, and no review is paid for:

- upstream rewrote its history
- a binary file, submodule or hidden character was added
- more changed lines than `maxChangedLines`

New authors, changed lock files, download addresses and CI files are passed to
the reviewer as hints.

When something is held, the output has a command to look at the change and one to
accept it (`input-mirrors approve <input> <rev>`). If upstream dropped the
reviewed commit from its branch, add `--reset`.

State (clones, first-seen times, verdicts) is in `~/.local/state/input-mirrors`,
so always run it from the same machine.

## Settings

`input-mirrors.json` holds the defaults. Each input can override `cooldownDays`,
`maxChangedLines`, `reviewer`, and `review` (`false` for data-only repos such as
host lists, which then only get the delay and checks).

To use a local model, give `reviewer` a `baseURL` that serves the Anthropic
Messages API, and that server's model name.

## Limits

The review lowers the odds of taking in a hijacked release. It isn't proof, and
it judges commits one at a time, so a backdoor spread over many harmless-looking
commits can pass. It also doesn't cover what an input downloads or builds from
elsewhere (its own flake inputs, crates, npm packages); it only sees those hashes
change.
