# git — declarative ~/.gitconfig (home-manager owns the file; it's a read-only
# store symlink, so imperative `git config --global` edits fail instead of drift).
#
# The [delta] + [interactive] sections are folded in from the old imperative
# Arch installer (user_scripts/arch_setup_scripts/scripts/052_git_config.sh,
# deleted). delta reads its own settings from gitconfig even when exec'd by
# diffnav, so these apply under the diffnav pager too. The script's
# `core.pager = delta` was NOT ported: git diff is deliberately wired to
# diffnav — add core.pager back if you want delta everywhere.
{ pkgs-unstable, ... }:

{
  programs.git = {
    enable = true;
    settings = {
      # diffnav for `git diff` (README: git config --global pager.diff diffnav);
      # delta is only a diffnav dependency (exec'd from PATH)
      pager.diff = "diffnav";
      delta = {
        navigate = true; # use n and N to move between diff sections
        side-by-side = true;
        line-numbers = true;
        hyperlinks = true;
        tabs = 2;
        true-color = "always";
        # omit the hunk header; force the file path to the top in a box
        hunk-header-style = "omit";
        file-style = "box bold yellow";
        file-decoration-style = "none";
        # wrap as many times as needed
        wrap-max-lines = 100;
      };
      # interactive `git add -p` diffs also render through delta
      interactive.diffFilter = "delta --color-only";
      user = {
        name = "Adophilus";
        email = "uchenna19of@gmail.com";
      };
    };
    # gitignore.io fetcher: `git ignore node,rust` → prints a .gitignore to stdout.
    # git runs !-aliases under /bin/sh (not $SHELL), hence the POSIX fn syntax.
    aliases.ignore = "!gi() { curl -sL https://www.toptal.com/developers/gitignore/api/$@ ;}; gi";
    package = pkgs-unstable.git;
  };
}
