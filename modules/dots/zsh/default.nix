{ pkgs, lib, ... }:

{
  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    enableCompletion = true;

    history = {
      size = 50000;
      save = 50000;
      ignoreAllDups = true;
      share = true;
      extended = true;
    };

    shellAliases = {
      ".." = "cd ..";
      "..." = "cd ../..";
      l = "eza --hyperlink -lbF --git";
      ls = "eza --hyperlink";
      tree = "eza --hyperlink --tree --level=2";
      j = "z";
      ji = "zi";
      reload = "exec zsh";
      dc = "docker compose --compatibility";
    };

    initContent = lib.mkOrder 1000 ''
      # ---- zsh options (mirrors ~/.dotfiles/zsh/zshrc) ----
      setopt AUTO_CD AUTO_PUSHD PUSHD_IGNORE_DUPS PUSHD_SILENT
      setopt COMPLETE_IN_WORD ALWAYS_TO_END AUTO_MENU COMPLETE_ALIASES
      setopt NO_BEEP INTERACTIVE_COMMENTS
      setopt HIST_REDUCE_BLANKS HIST_FCNTL_LOCK

      # ---- Emacs keybindings + fish-like prefix search on arrows ----
      bindkey -e
      autoload -U up-line-or-beginning-search down-line-or-beginning-search
      zle -N up-line-or-beginning-search
      zle -N down-line-or-beginning-search
      bindkey "^[[A" up-line-or-beginning-search
      bindkey "^[[B" down-line-or-beginning-search

      # ---- Autosuggestions / syntax-highlighting tuning ----
      ZSH_AUTOSUGGEST_USE_ASYNC=true
      ZSH_AUTOSUGGEST_STRATEGY=(history completion)
      ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=20
      ZSH_HIGHLIGHT_MAXLENGTH=300

      # ---- fzf-tab completion styles ----
      zstyle ':completion:*:descriptions' format '[%d]'
      zstyle ':completion:*' list-colors "''${(s.:.)LS_COLORS}"
      zstyle ':completion:*' menu no
      zstyle ':completion:*:git-checkout:*' sort false
      zstyle ':fzf-tab:complete:cd:*'         fzf-preview 'eza -1 --color=always --icons=auto $realpath 2>/dev/null'
      zstyle ':fzf-tab:complete:__zoxide_z:*' fzf-preview 'eza -1 --color=always --icons=auto $realpath 2>/dev/null'
      zstyle ':fzf-tab:*' switch-group '<' '>'

      # ---- Functions (from ~/.dotfiles/zsh/functions.sh) ----
      cdd() { cd "$(ls -d -- */ | fzf)" || echo "Invalid directory"; }
      ports() { lsof -iTCP -sTCP:LISTEN -i -n -P | grep LISTEN | fzf; }
      gbranch() { git checkout "$(git branch | fzf | tr -d '[:space:]')"; }
    '';

    plugins = [
      {
        name = "fzf-tab";
        src = pkgs.zsh-fzf-tab;
        file = "share/fzf-tab/fzf-tab.plugin.zsh";
      }
    ];
  };

  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.eza = {
    enable = true;
    enableZshIntegration = false; # we manage aliases ourselves above
  };

  home.packages = with pkgs; [
    ripgrep
    fd
    bat
    jq
    htop
    tmux
  ];
}
