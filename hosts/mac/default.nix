{ pkgs, username, ... }:

{
  # ─── User ────────────────────────────────────────────────────────────────
  users.users.${username} = {
    name = username;
    home = "/Users/${username}";
  };

  # Current nix-darwin requires this for options that apply to one user
  # (homebrew, defaults, etc.).
  system.primaryUser = username;

  # ─── Nix ─────────────────────────────────────────────────────────────────
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    trusted-users = [ "@admin" username ];
  };

  nixpkgs.config.allowUnfree = true;
  nixpkgs.hostPlatform = "aarch64-darwin";

  # `false` avoids a clash with the /etc/nix/nix.conf written by the classic
  # installer on the first switch. Once everything works you can set it to
  # `true` (move /etc/nix/nix.conf away first).
  nix.enable = false;
  security.pam.services.sudo_local.enable = false;

  # ─── System packages (minimal; most of them live in home-manager) ───────
  environment.systemPackages = with pkgs; [
    git
    vim
  ];

  # ─── Homebrew (declared, not installed; brew is already in /opt/homebrew)
  homebrew = {
    enable = true;
    onActivation = {
      autoUpdate = false;
      upgrade = false;
      cleanup = "none";  # change to "zap" once you trust the declared list
    };

    taps = [
      "bramstein/webfonttools"
      "hashicorp/tap"
      "mongodb/brew"
    ];

    brews = [
      # Core CLI
      "curl" "rsync" "htop" "ripgrep" "fzf" "zoxide" "eza"
      "diff-so-fancy" "starship" "watchexec" "just" "xan"
      # Shell plugins
      "zsh-autosuggestions" "zsh-syntax-highlighting" "fzf-tab"
      # Git / GitHub
      "gh" "gitui" "git-filter-repo" "bfg" "pre-commit"
      # Tmux
      "tmux" "tmux-mem-cpu-load" "reattach-to-user-namespace"
      # Process mgmt
      "mprocs" "overmind"
      # Network / security
      "nmap" "mkcert" "tailscale" "mole"
      # Containers / k8s / infra
      "docker" "k9s" "minikube" "kustomize" "kube-linter"
      "hashicorp/tap/terraform"
      # Languages / runtimes
      "fnm" "pnpm" "pyenv" "python@3.14"
      # Databases
      "mongosh" "mongodb/brew/mongodb-database-tools"
      # Media / fonts
      "ffmpeg" "rtmpdump" "typst"
      "bramstein/webfonttools/sfnt2woff-zopfli"
      # Linters / formatters
      "actionlint" "yamllint"
      # Android / mobile
      "apktool" "jadx"
      # Build tooling
      "cmake" "meson" "ninja"
      # Misc
      "aoe" "libmodbus"
    ];

    casks = [
      # Terminals / editors
      "iterm2" "kitty" "visual-studio-code"
      # Comms
      "slack" "whatsapp"
      # Productivity
      "notion" "divvy" "itsycal" "menumeters" "maccy"
      "appcleaner" "suspicious-package"
      # Database / network
      "dbeaver-community" "mitmproxy" "ngrok"
      # Media
      "vlc"
      # Mobile
      "android-file-transfer"
    ];
  };

  # ─── macOS defaults (examples; uncomment what you want) ────────────────
  system.defaults = {
    NSGlobalDomain = {
      # AppleInterfaceStyle = "Dark";
      # KeyRepeat = 2;
      # InitialKeyRepeat = 15;
      # ApplePressAndHoldEnabled = false;
    };
    dock = {
      # autohide = true;
      # tilesize = 48;
      # show-recents = false;
    };
    finder = {
      # AppleShowAllExtensions = true;
      # ShowPathbar = true;
      # FXEnableExtensionChangeWarning = false;
    };
  };

  # ─── Shell ──────────────────────────────────────────────────────────────
  programs.zsh.enable = true;

  # ─── State version (do not change after the first switch) ───────────────
  system.stateVersion = 5;
}
