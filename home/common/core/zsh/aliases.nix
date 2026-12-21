{
  pkgs,
  lib,
  osConfig,
  ...
}:
let
  devFolder = "~/dev";
  devTalon = "${devFolder}/talon";
  devNix = "${devFolder}/nix";
  devPublic = "~/public/source/";
  devConfig = "${devNix}/config";
in
{
  whichreal = ''function _whichreal(){ (alias "$1" >/dev/null 2>&1 && (alias "$1" | sed "s/.*=.\(.*\).../\1/" | xargs which)) || which "$1"; }; _whichreal'';
  edit = "code -w";
  less = "bat --style=plain";
  cat = "bat --paging=never";
  ldt = "eza -TD"; # list directory tree
  tree = "eza -T";
  gdb = "gdb -q";
  du = "dust";
  # FIXME: Switch this to a function since you always do 'df -h'
  df = "duf";
  calc = "eva";
  c = "clear";
  hd = "hexyl --border none";
  hexdump = "hexyl --border none";
  # Path to real rm and rmdir in coreutils. This is so we can not use rmtrash for big files
  rrm = "/run/current-system/sw/bin/rm";
  rrmdir = "/run/current-system/sw/bin/rmdir";
  rm = "rmtrash";
  rmdir = "rmdirtrash";
  journactl = "journalctl --no-pager";
  unzip = "7z x";
  genpasswd = "bw generate --words 5 --includeNumber --ambiguous --separator '-' -p -c";

  # file searching
  fdi = "fd -I"; # fd with --no-ignore
  rg = "rg -M300";
  rgi = "rg -M300 --hidden --no-ignore";

  biggest = "find . -printf '%s %p\n'|sort -nr|head";
  myip = "dig +short myip.opendns.com @resolver1.opendns.com";

  bump = "bump_lock";
  bumps = "bump_locks";

  # lsusb
  lsusb = "cyme --tree";

  # see where a shell command is linked in the nix-store
  ltw = "linktree -w";

  # nix
  nr = "nix run .";
  nri = "nix run . --impure";
  nfu = "nix flake update";
  nfui = "nix flake lock --update-input";
  nfm = "nix flake metadata";
  nbp = "nix-build -E 'with import <nixpkgs> {}; pkgs.callPackage ./package.nix {}'"; # nbp: nix build package
  nrp = "nix run -E 'with import <nixpkgs> {}; pkgs.callPackage ./package.nix {}'"; # nrp: nix run package
  nswp = "nix shell nixpkgs#"; # nsw: nix shell with package
  nlg = "sudo nix-env --list-generations --profile /nix/var/nix/profiles/system"; # nlg: list generation
  nlgc = "sudo nix-env --list-generations --profile /nix/var/nix/profiles/system | grep current "; # nlgc: list generation current
  ncs = "REPO_PATH=$PWD nh os switch --no-nom . -- --impure"; # ncs = nix config switch
  nrepl = ''
    nix repl --option experimental-features "flakes pipe-operators" \
    --expr 'rec { pkgs = import <nixpkgs>{}; lib = pkgs.lib; }'
  '';
  toml2nix = "${pkgs.writeScript "toml2nix" ''
    nix eval --impure --expr 'builtins.fromTOML (builtins.readFile "'$1'")' | ${lib.getExe pkgs.nixfmt} -
  ''}";
  noctalia2nix = "noctalia config export > /tmp/noctalia.toml; toml2nix /tmp/noctalia.toml";

  # nftables
  nftls = "sudo nft -at list ruleset"; # list all tables and chains
  nftlsi = "sudo nft -at list chain inet nixos-fw input-allow"; # list the allow chain for the main table

  dmesg = "sudo dmesg -H";
  # finding
  t = "tree";

  # processes
  p = "ps -ef";
  pg = "procs ";
  k = "kill";
  k9 = "kill -9";
  kf = "ps -e | fzf | awk '{print $1}' | xargs kill";

  h = "history";

  # folders

  # Directory convenience
  ".h" = "cd ~"; # Because I find pressing ~ tedious"
  cdr = "cd-gitroot";
  ".r" = "cd-gitroot";
  cdpr = "..; cd-gitroot";
  "..r" = "..; cd-gitroot";

  zf = "cdf"; # Fuzzy jump to folder of file under tree
  zd = "cdd"; # Fuzzy jump to directory under tree

  ## talon
  ctc = "cd ${devTalon}/fidgetingbits-talon";
  ctp = "cd ${devTalon}/private";
  cnt = "cd ${devTalon}/neovim-talon";
  ctn = "cd ${devTalon}/talon.nvim";
  ccn = "cd ${devTalon}/cursorless.nvim";
  ccl = "cd ${devTalon}/cursorless";

  ## docs
  cwa = "cd wiki/abbot";
  cwp = "cd wiki/personal";
  cdb = "cd dev/blog";

  ## nix config
  cnb = "cd  ${devConfig}";
  cnc = "cd  ${devConfig}/nix-config";
  cnn = "cd  ${devConfig}/neovim";
  cns = "cd  ${devConfig}/nix-secrets";
  cni = "cd  ${devConfig}/introdus";
  cna = "cd  ${devConfig}/nix-assets";
  cnin = "cd ${devConfig}/introdus/wrappers/neovim";

  ## other nix forks
  cnh = "cd ${devNix}/nixos-hardware";
  cnp = "cd ${devNix}/nixpkgs";
  cne = "cd ${devNix}/emergentmind-nix-config";
  cpn = "cd ${devPublic}/nix";

  ## misc
  clm = "cd /var/lib/llm/models";

  ## rust cargo
  cr = "cargo run";
  ch = "cargo help";
  cb = "cargo build";
  cbr = "cargo build --release";
  ct = "cargo test";
  cf = "cargo fmt";

  # justfiles
  j = "just";
  # FIXME: These should be devshell-specific aliases for nix-config
  jr = "just rebuild";
  jb = "just boot";
  jrt = "just rebuild-trace";
  jl = "just --list";
  jup = "just update";
  jug = "just upgrade";
  d = "just dev";

  # direnv
  da = "direnv allow";
  dr = "direnv reload";
  dar = "direnv allow && direnv reload";

  # prevent accidental killing of single characters
  pkill = "pkill -x";

  # easy disassembly
  dis-aarch64 = "r2 -q -a arm -b 64 -c 'pD'";
  dis-arm = "r2 -q -a arm -b 32 -c 'pD'";
  dis-x64 = "r2 -q -a x86 -b 64 -c 'pD'";
  dis-x86 = "r2 -q -a x86 -b 32 -c 'pD'";

  # systemctl services
  # FIXME: This needs to be smarter, like showing the first script or the second if it's bash, so a function
  sc-cat-script = "f() { cat $(sc-cat $@ | grep ExecStart | cut -f2 -d=) }; f";

  # journalctl
  # SYSTEMD_LESS=FRX prevents line truncation
  # jc = "SYSTEMD_LESS=FRX journalctl";
  # jcu = "SYSTEMD_LESS=FRX journalctl --user";

  # backup
  bbi = "borg-backup-init";
  bbl = "borg-backup-list";
  bbbl = "borg-backup-break-lock";
  bbm = "borg-backup-mount";
  bbu = "borg-backup-umount";
  bbh = "borg-backup-help";
  bbr = "borg-backup-restore";
  bbt = "tldr borg-backup";

  # top
  top = "btm";
  htop = "btm";

  # ssh
  sshnc = "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o GlobalKnownHostsFile=/dev/null"; # sshnc = ssh no checks
  scpnc = "scp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o GlobalKnownHostsFile=/dev/null"; # scpnc = scp no checks
  # Helper if haven't set up explicit host entry
  ssh-unlock = "ssh -i~/.ssh/id_yubikey -oUserKnownHostsFile=/dev/null -oGlobalKnownHostsFile=/dev/null -oport=10022 -lroot";

  # Force alias use with xargs
  # https://unix.stackexchange.com/questions/141367/have-xargs-use-alias-instead-of-binary/244516#244516
  xargs = "xargs ";

  # quick execution of any alias I forget
  kyd = "alias | fzf --height=50% --layout=reverse --info=inline --border --preview 'echo {}' --preview-window=up:3:hidden:wrap --bind '?:toggle-preview' | cut -d'=' -f1 | xargs -I {} zsh -c '{}'";

  # Sometimes touchpad stops working and it seems like cycling this option fixes it
  kb-reset = "sudo modprobe -r hid_multitouch && sudo modprobe hid_multitouch";

  # bootstrapping a host without an ethernet port requires manually connecting to the AP
  # since minimal doesn't have access to sops secrets yet
  # FIXME: double check that's entirely true, but for sure minimal had to manual connect
  # to wifi on ossa... maybe just need to add wifi to the manual build on systems that
  # have wifi set in hostSpec?
  wifi-connect = "wifi-connect() { nmcli device wifi connect $1 --ask }; wifi-connect";

  count-extensions = "find . -type f | sed 's/.*\.//' | sort | uniq -c | sort -nr";
  ak = "anki-cli";
}
// lib.optionalAttrs (osConfig.hostSpec.hostName != "ooze") {
  # The WoL packet has to come from a box that is on the same wired network as oppo
  # so proxy through one
  wake-oppo = "ssh ooze 'wake-oppo'";

  # Dump the llama-swap cache
  llmls = "sudo ls /var/cache/llama-swap/ && ls /var/lib/llm/models/";

  # Show battery output
  battery = "upower -i /org/freedesktop/UPower/devices/battery_BAT1";

  # networking
  traceroute = "tracepath";
  tp = "tracepath";

  ts = "tailscale";
  tsl = "tailscale login";
  tsu = "tailscale up";
  tsd = "tailscale down";
  tssh = "tailscale ssh";
  tss = "tailscale status";
  tsh = "tailscale help";
  tsv = "tailscale version";

  pause = "read -p 'Press [Enter] key to continue...'";
}
