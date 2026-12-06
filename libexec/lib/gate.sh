#!/bin/sh
# gate.sh — the wait-then-refuse gate of claude_create_or_resume: one claude
# per conversation. Source it; it defines gate_wait and nothing else.
#
# POSIX sh on purpose, so both bash and zsh can source it. So: no [[ ]], no arrays,
# no ${var//}, every expansion quoted, and nothing that depends on word-splitting an unquoted
# *parameter* (zsh does not split those; it does split command substitution).
#
# Typical use:
#   . "$(dirname "$0")/lib/gate.sh"
#   gate_wait "label" 5 finder_fn || exit 1   # wait-then-refuse, no lock at all
#
# Global: GATE_HOLDER (last pid seen holding the gate).

GATE_HOLDER=

# gate_wait <label> <secs> <finder> — the wait-then-refuse policy.
# <finder> names a shell function that prints the pid of a LIVE holder, or
# nothing. A holder on its way out (a pane just closed, a loop shutting down)
# lets go within a second or two; a real duplicate does not. Polls every 0.2s
# for up to <secs>, returns 0 the moment the gate is clear, otherwise prints
# the refusal and returns 1. Leaves the last pid seen in GATE_HOLDER.
gate_wait() {
  _gw_label="$1"
  _gw_secs="$2"
  _gw_finder="$3"
  _gw_tries=$(( _gw_secs * 5 ))
  [ "$_gw_tries" -ge 1 ] || _gw_tries=1
  _gw_i=0
  _gw_seen=0
  GATE_HOLDER=
  while :; do
    GATE_HOLDER=$("$_gw_finder" 2>/dev/null) || :
    [ -n "$GATE_HOLDER" ] || return 0
    if [ "$_gw_seen" -eq 0 ]; then
      _gw_seen=1
      echo "$_gw_label: held by pid $GATE_HOLDER; waiting for it to exit..." >&2
    fi
    _gw_i=$(( _gw_i + 1 ))
    [ "$_gw_i" -lt "$_gw_tries" ] || break
    sleep 0.2
  done
  echo "$_gw_label: already running (pid $GATE_HOLDER); not starting another" >&2
  return 1
}
