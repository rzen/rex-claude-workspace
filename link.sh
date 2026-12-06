#!/bin/sh
# link.sh [--prefix DIR] [--refresh|--remove|--check] [--no-path-note]: put
# this checkout's commands (every file in bin/: rproj, rtab, rstart, ...) on
# your PATH as symlinks DIR/<cmd> -> <checkout>/bin/<cmd>. DIR defaults to
# ~/.local/bin; a relative DIR is taken from the current directory.
# Nothing needs these links: the Rex palette actions and the claude panes run
# the commands by full path. They only let you type the commands in a
# terminal, which is why linking is optional (install.sh asks, default no).
# Symlinks work because the scripts resolve their real directory (${0:A:h}).
# It never replaces what is not its own: a regular file, or a symlink that
# points somewhere else that exists, is "skipped" with a message, so DIR can
# be shared with other packages. A symlink named like one of the commands
# whose target no longer exists (the checkout was moved) is replaced. Dead
# links into this checkout's bin/, for commands that no longer exist, are
# removed. After linking it says whether DIR is on PATH for a login zsh, and
# if not, the line to add to ~/.zprofile (it never edits that file itself;
# --no-path-note leaves this out, for install.sh, which asks about it).
#   --refresh  the same, but only when DIR already holds a link of ours (one
#              into this checkout's bin/, or a dangling one named like a
#              command that pointed at some .../bin/<cmd>); otherwise does
#              nothing and prints nothing. Updates use this, so they never
#              create links for someone who chose not to have them.
#   --remove   remove the symlinks in DIR that point into this checkout's bin/
#   --check    for each command, whether its name is free in DIR, already our
#              link, or taken (by a file in DIR, or by another command a
#              login zsh finds on PATH). Changes nothing; exits 0.

set -eu

here=$(cd "$(dirname "$0")" && pwd -P)
dir="$HOME/.local/bin"
mode=link
path_note=1

usage() { echo "usage: link.sh [--prefix DIR] [--refresh | --remove | --check] [--no-path-note]"; }
while [ $# -gt 0 ]; do
  case $1 in
    --prefix) [ $# -ge 2 ] || { echo "link.sh: --prefix needs a directory" >&2; exit 2; }
              dir=$2; shift 2 ;;
    --refresh) mode=refresh; shift ;;
    --remove) mode=remove; shift ;;
    --check) mode=check; shift ;;
    --no-path-note) path_note=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

# abspath <path>: <path> with a leading ~ expanded and made absolute
abspath() {
  case $1 in
    "~") _a=$HOME ;;
    "~/"*) _a="$HOME/${1#\~/}" ;;
    /*) _a=$1 ;;
    *) _a="$(pwd)/$1" ;;
  esac
  while :; do case $_a in */) [ "$_a" = / ] && break; _a=${_a%/} ;; *) break ;; esac; done
  # tidy up . and .. where the directory, or its parent, exists already
  if [ -d "$_a" ]; then _a=$(cd "$_a" && pwd)
  elif [ -d "$(dirname "$_a")" ]; then _a="$(cd "$(dirname "$_a")" && pwd)/$(basename "$_a")"
  fi
  printf '%s' "$_a"
}
dir=$(abspath "$dir")

# target <link>: where <link> points, made absolute (relative to its directory)
target() {
  _t=$(readlink "$1") || _t=
  case $_t in /*) ;; *) _t="$(dirname "$1")/$_t" ;; esac
  printf '%s' "$_t"
}

# ours <link>: whether <link> points into this checkout's bin/ (as written,
# or once the directory it names is resolved)
ours() {
  _o=$(target "$1")
  case $_o in "$here"/bin/*) return 0 ;; esac
  [ "$(cd "$(dirname "$_o")" 2>/dev/null && pwd -P)" = "$here/bin" ]
}

# dangling <path>: a symlink whose target does not exist
dangling() { [ -L "$1" ] && [ ! -e "$1" ]; }

# is_cmd <name>: one of this checkout's commands
is_cmd() { [ -f "$here/bin/$1" ]; }

# shq <string>: <string> as one shell word: as is when that is safe, else in
# single quotes ('\'' for a quote inside), so nothing in it is expanded
shq() {
  case $1 in
    ''|*[!A-Za-z0-9_./+,:@-]*) printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")" ;;
    *) printf '%s' "$1" ;;
  esac
}

# shpath <path>: <path> as one shell word, a leading $HOME kept symbolic
shpath() {
  case $1 in
    "$HOME") printf '"$HOME"' ;;
    "$HOME"/*) printf '"$HOME"/%s' "$(shq "${1#"$HOME"/}")" ;;
    *) shq "$1" ;;
  esac
}

# on_login_path <dir>: whether a login zsh has <dir> on PATH (the installer's
# own PATH can say yes while a new terminal's login shell says no)
on_login_path() {
  case ":$(zsh -lc 'printf %s "$PATH"' 2>/dev/null):" in
    *":$1:"*) return 0 ;;
  esac
  return 1
}

# skipped <what>: report a name left alone (not on --refresh: the person who
# set up the links has seen it already)
skipped() { [ "$mode" = refresh ] || echo "skipped $1" >&2; }

# link_all: create or refresh the links, then clean up dead ones of ours
link_all() {
  mkdir -p "$dir" || { echo "link.sh: cannot create $dir" >&2; exit 1; }
  _changed=0
  for src in "$here"/bin/*; do
    [ -f "$src" ] || continue
    dst="$dir/$(basename "$src")" _msg="linked $dir/$(basename "$src")"
    if [ -L "$dst" ]; then
      _l=$(target "$dst")
      [ "$_l" = "$src" ] && continue
      if ours "$dst"; then :
      elif dangling "$dst"; then _msg="relinked $dst (it pointed to $_l, which no longer exists)"
      else skipped "$dst (a symlink to $_l, not this checkout)"; continue
      fi
    elif [ -e "$dst" ]; then
      skipped "$dst (exists and is not a symlink)"
      continue
    fi
    ln -sfn "$src" "$dst"
    echo "$_msg"; _changed=1
  done
  for dst in "$dir"/*; do
    dangling "$dst" && ours "$dst" || continue
    is_cmd "$(basename "$dst")" && continue
    rm "$dst"; echo "removed $dst (no longer a command)"; _changed=1
  done
  [ "$mode" = refresh ] || [ "$_changed" -eq 1 ] || echo "the commands in $dir are up to date"
}

# has_links: whether $dir already holds a link of ours, for --refresh
has_links() {
  [ -d "$dir" ] || return 1
  for dst in "$dir"/*; do
    [ -L "$dst" ] || continue
    ours "$dst" && return 0
    _n=$(basename "$dst")
    if dangling "$dst" && is_cmd "$_n"; then
      case $(target "$dst") in */bin/"$_n") return 0 ;; esac
    fi
  done
  return 1
}

# remove_all: remove the links in $dir that point into this checkout's bin/
remove_all() {
  _r_n=0
  if [ -d "$dir" ]; then
    for dst in "$dir"/*; do
      [ -L "$dst" ] && ours "$dst" || continue
      rm "$dst"; echo "removed $dst"; _r_n=$((_r_n + 1))
    done
  fi
  [ "$_r_n" -gt 0 ] || echo "no links into $here/bin in $dir"
}

# path_note: say whether $dir is on a login zsh's PATH, and if not, the line
path_note() {
  if on_login_path "$dir"; then
    echo "$dir is on PATH for login shells: the commands work in a new terminal."
  else
    echo "$dir is not on PATH for login shells. To type the commands in a terminal, add this"
    echo "line to ${ZDOTDIR:-$HOME}/.zprofile and open a new terminal:"
    echo "    export PATH=$(shpath "$dir"):\"\$PATH\""
  fi
}

# check: one line per command, saying whether its name is free
check() {
  _c_names=
  for src in "$here"/bin/*; do [ -f "$src" ] && _c_names="$_c_names $(basename "$src")"; done
  # what a new terminal's login shell finds for each name, else this PATH
  # shellcheck disable=SC2086
  _c_found=$(zsh -lc 'for c in "$@"; do printf "%s\t%s\n" "$c" "$(command -v -- "$c" 2>/dev/null)"; done' zsh $_c_names 2>/dev/null) ||
    _c_found=$(for c in $_c_names; do printf '%s\t%s\n' "$c" "$(command -v -- "$c" 2>/dev/null || :)"; done)
  echo "The command names in $dir and on PATH:"
  for name in $_c_names; do
    dst="$dir/$name"
    _c_on=$(printf '%s\n' "$_c_found" | awk -F '\t' -v n="$name" '$1 == n { print $2; exit }')
    # a name that resolves to this checkout (directly or through a link) is ours
    if [ -n "$_c_on" ] && [ -e "$_c_on" ]; then
      [ "$(cd "$(dirname "$_c_on")" && pwd -P)/$(basename "$_c_on")" = "$here/bin/$name" ] && _c_on=
      [ -L "$_c_on" ] && ours "$_c_on" && _c_on=
    fi
    if [ -L "$dst" ] && ours "$dst"; then _c_st="already linked to this checkout"
    elif dangling "$dst"; then _c_st="a dead link in $dir (to $(target "$dst")); linking replaces it"
    elif [ -L "$dst" ]; then _c_st="taken: $dst is a link to $(target "$dst"); linking skips it"
    elif [ -e "$dst" ]; then _c_st="taken: $dst exists; linking skips it"
    else _c_st="free in $dir"
    fi
    case $_c_on in
      ''|"$dst") ;;
      *) _c_st="$_c_st; another $name is on PATH: $_c_on" ;;
    esac
    printf '  %-10s %s\n' "$name" "$_c_st"
  done
  return 0
}

case $mode in
  link) link_all; [ "$path_note" -eq 0 ] || path_note ;;
  refresh) if has_links; then link_all; fi ;;
  remove) remove_all ;;
  check) check ;;
esac
