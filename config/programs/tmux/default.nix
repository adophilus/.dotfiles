{ lib, ... }:

{
  # Copies ONLY the config files (tmux.conf + tmux.conf.local + restore-on-start.sh)
  # — leaves the plugins/ directory (installed by TPM at runtime) untouched.
  home.activation.copyTmuxConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p $HOME/.config/tmux
    run cp -f ${../../../home/.config/tmux/tmux.conf} $HOME/.config/tmux/tmux.conf
    run cp -f ${../../../home/.config/tmux/tmux.conf.local} $HOME/.config/tmux/tmux.conf.local
    run cp -f ${../../../home/.config/tmux/restore-on-start.sh} $HOME/.config/tmux/restore-on-start.sh
    run chmod u+w $HOME/.config/tmux/tmux.conf $HOME/.config/tmux/tmux.conf.local
    run chmod +x $HOME/.config/tmux/restore-on-start.sh
  '';
}
