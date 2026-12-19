#!/usr/bin/env bash
# Restore the last tmux-resurrect snapshot once per tmux server start.
#
# Why not tmux-continuum's auto-restore: it guards with a process-count
# heuristic ("more tmux processes than server+1 => another server running").
# While oh-my-tmux's config loads it spawns transient tmux client processes,
# so the heuristic misfires on every boot and restore silently never fires.
# This script owns the decision instead.
#
# Armed from tmux.conf.local after the plugin lines:
#   run -b 'bash ~/.config/tmux/restore-on-start.sh'
#
# The @restored-once flag lives in server memory, so it is fresh on every
# server start (boot -> restore fires) and already set on config reloads
# (prefix + r -> skip, so a reload can never clobber live sessions).
#
# An ancestor of this process is the tmux server that spawned the run-shell
# job; its listening unix socket is the authoritative handle for that server.
# (Formats like #{socket_path} expand empty during server-start config load,
# so tmux.conf.local cannot pass it in. We walk parents because sh -c may
# exec-tail-call a single command, putting the server at any chain depth.)
p="$(ps -o ppid= -p $$ | tr -d ' ')"
while [ -n "$p" ] && [ "$p" != "1" ] && [ "$(ps -o comm= -p "$p" 2>/dev/null)" != "tmux" ]; do
  p="$(ps -o ppid= -p "$p" | tr -d ' ')"
done
[ "${p:-1}" != "1" ] || exit 0
sock="$(lsof -a -p "$p" -U 2>/dev/null | awk '$5 == "unix" && $NF ~ /^\// {print $NF; exit}')"
[ -n "$sock" ] || exit 0
sleep 3
tmux -S "$sock" list-sessions >/dev/null 2>&1 || exit 0  # server died meanwhile
[ -n "$(tmux -S "$sock" show -gv @restored-once 2>/dev/null)" ] && exit 0
tmux -S "$sock" set -g @restored-once yes
restore="$(tmux -S "$sock" show -gv @resurrect-restore-script-path 2>/dev/null)"
[ -x "$restore" ] && exec "$restore"
