# Git config — reusable home-manager module.
# Platform-agnostic: uses ~ paths so it works on darwin and nixos.
{ ... }:

{
  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "Daniel Biedma";
        email = "danielbiedma@seedtag.com";
      };
      core = {
        editor = "code --wait";
        ignorecase = false;
        excludesfile = "~/.gitignore_global";
      };
      init.defaultBranch = "main";
      color.ui = true;
      apply.whitespace = "fix";
      merge.log = true;
      pager = {
        branch = false;
        diff = "diff-so-fancy | less --tabs=4 --RAW-CONTROL-CHARS --pattern '^(Date|added|deleted|modified|renamed): '";
        show = "diff-so-fancy | less --tabs=4 --RAW-CONTROL-CHARS --pattern '^(Date|added|deleted|modified|renamed): '";
      };
      "difftool \"sourcetree\"" = {
        cmd = ''opendiff "$LOCAL" "$REMOTE"'';
        path = "";
      };
      "mergetool \"sourcetree\"" = {
        cmd = ''/Applications/Sourcetree.app/Contents/Resources/opendiff-w.sh "$LOCAL" "$REMOTE" -ancestor "$BASE" -merge "$MERGED"'';
        trustExitCode = true;
      };
      "filter \"lfs\"" = {
        required = true;
        clean = "git-lfs clean -- %f";
        smudge = "git-lfs smudge -- %f";
        process = "git-lfs filter-process";
      };
      include.path = "~/.gitconfig_local";
    };
  };
}
