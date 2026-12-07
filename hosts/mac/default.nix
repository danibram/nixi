{ pkgs, username, ... }:

{
  # ─── User ────────────────────────────────────────────────────────────────
  users.users.${username} = {
    name = username;
    home = "/Users/${username}";
  };

  # Requerido por nix-darwin moderno cuando se usan opciones que afectan
  # a un user concreto (homebrew, defaults, etc.).
  system.primaryUser = username;

  # ─── Nix ─────────────────────────────────────────────────────────────────
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    trusted-users = [ "@admin" username ];
  };

  nixpkgs.config.allowUnfree = true;
  nixpkgs.hostPlatform = "aarch64-darwin";

  # `false` evita conflictos con /etc/nix/nix.conf del instalador clásico
  # en el primer switch. Cuando todo funcione puedes ponerlo en `true`
  # (mueve /etc/nix/nix.conf antes).
  nix.enable = false;
  security.pam.services.sudo_local.enable = false;

  # ─── System packages (mínimo; lo grueso va en home-manager) ─────────────
  environment.systemPackages = with pkgs; [
    git
    vim
  ];

  # ─── Homebrew (declarado, no instalado — brew ya está en /opt/homebrew) ─
  homebrew = {
    enable = true;
    onActivation = {
      autoUpdate = false;
      upgrade = false;
      cleanup = "none";  # cámbialo a "zap" cuando confíes en la lista declarada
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

  # ─── macOS defaults (ejemplos — descomenta lo que te interese) ──────────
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

  # ─── State version (no tocar tras el primer switch) ─────────────────────
  system.stateVersion = 5;
}
