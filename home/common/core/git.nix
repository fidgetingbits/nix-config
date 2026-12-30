# All users get git no matter what, but most additional settings are added by
# modules/home/development/git.nix, introdus
{
  pkgs,
  lib,
  ...
}:
{
  home.packages = [
    pkgs.delta # git diff tool
  ];

  introdus.color-conventional-commits = {
    enable = true;
  };

  programs.git = {
    package = pkgs.gitFull;
    enable = true;

    settings = {
      core.pager = "delta";
      delta = {
        enable = true;
        features = "side-by-side line-numbers hyperlinks commit-decoration";
      };
      alias.edit = "!$EDITOR $(git status --porcelain | awk '{print $2}')";
    };
  };

  # I want to default to glo for my muscle memory gl now, so adding a gll (long)
  programs.zsh = {
    shellAliases = {
      gll = "git log";
      gllv = "git log --show-signature --format=fuller";
      gl = lib.mkForce "glo";
      # Copy the last commit id from a branch
      glc = "git-last-commit";
      glcf = "git-fuzzy-find-commit";
      gcpe = "git cherry-pick --edit";
      gcpn = "git cherry-pick --no-commit";
      gcpcl = "git-cherry-pick-claude";
    };
    initContent =
      lib.mkAfter # bash
        ''
          # Print the last commit of the current or specified branch and it to
          # the clipboard
          git-last-commit() {
            if ! git rev-parse --is-inside-work-tree >/dev/null; then
              return 1
            fi
            commit=$(git log --oneline "$@" | head -1 | awk "{print \$1}")
            git rev-parse "$commit" | wl-copy
            echo "$(wl-paste)"
          }

          # Fuzzy find the specified commit of the current or specified branch.
          # Print it and copy it to the clipboard
          # FIXME: Add a -f argument so you can fzf select the worktree, then fzf select multiple commits
          # this way we can map it to something like c-g c-c and select multiple commits to cherry pick, etc
          git-fuzzy-find-commit() {
            if ! git rev-parse --is-inside-work-tree >/dev/null; then
              return 1
            fi
            commit=$(glo "$@" | \
              fzf --ansi --preview "git show --color=always {1}" | \
              sed 's/\x1b\[[0-9;]*m//g' | \
              awk "{print \$1}"
            )
            git rev-parse "$commit" | wl-copy
            echo "$(wl-paste)"
          }

          # Cherry-pick every commit of a claude/ branch that isn't in the current
          # branch yet, as your own signed commits with only the subject line as
          # the message.
          git-cherry-pick-claude() {
            if [[ $# -ne 1 ]]; then
              echo "Usage: git-cherry-pick-claude BRANCH" >&2
              return 1
            fi
            local base branch todo ret
            base=$(git rev-parse HEAD) || return 1
            git fetch --quiet origin || echo "Fetch failed, using the last fetched commits" >&2
            for branch in "origin/$1" "$1"; do
              git rev-parse --verify --quiet "$branch^{commit}" >/dev/null && break
              branch=""
            done
            if [[ -z $branch ]]; then
              echo "No branch named $1" >&2
              return 1
            fi

            todo=$(mktemp) || return 1
            # Skipping a pick leaves HEAD at the commit before it, so make sure to
            # never amend the one we started from
            git log --reverse --no-merges --cherry-pick --right-only \
              --format="pick %H %s%nexec test \$(git rev-parse HEAD) = $base || git commit --amend --quiet --reset-author -S -m \"\$(git log -1 --format=%%s)\"" \
              "HEAD...$branch" >"$todo"
            if [[ ! -s $todo ]]; then
              echo "Nothing to pick from $branch"
              rm -f "$todo"
              return 0
            fi
            # Picks aren't signed, because the amend right after signs them
            GIT_SEQUENCE_EDITOR="cp '$todo'" git rebase --interactive --autostash \
              --no-gpg-sign --reschedule-failed-exec HEAD
            ret=$?
            rm -f "$todo"
            [[ $ret -eq 0 ]] && git --no-pager log --oneline "$base..HEAD"
            return $ret
          }

          _git-cherry-pick-claude() {
            local -a branches
            branches=(''${(f)"$(git for-each-ref --format='%(refname:lstrip=3)' \
              'refs/remotes/origin/claude/**' 2>/dev/null)"})
            compadd -a branches
          }
          compdef _git-cherry-pick-claude git-cherry-pick-claude
        '';
  };

}
