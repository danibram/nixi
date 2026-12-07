# Starship prompt — reusable home-manager module.
{ ... }:

{
  programs.starship = {
    enable = true;
    enableZshIntegration = true;

    settings = {
      # Single-line on purpose: the original starship.toml uses TOML
      # line-continuation `\<newline>` to span lines visually while keeping
      # the parsed value on one line — that escape only works inside TOML
      # multi-line strings written by hand, not when serialized from Nix.
      format = "$cmd_duration$directory$git_branch$git_state$git_status$character";

      directory = {
        style = "bold";
        format = "[$path ]($style)";
        fish_style_pwd_dir_length = 1;
        disabled = false;
      };

      git_branch.format = ''\($branch\)'';

      git_status = {
        format = "($style)[$ahead_behind]($style)";
        style = "purple";
      };

      git_state.format = "$state( $progress_current/$progress_total) ";

      cmd_duration = {
        min_time = 500;
        format = "⏱ [$duration](bold yellow) ";
      };

      character = {
        format = "$symbol ";
        success_symbol = "[❯](#50fa7b)";
        error_symbol = "[❯](red)";
        vimcmd_symbol = "[❮](green)";
      };

      line_break.disabled = true;
    };
  };
}
