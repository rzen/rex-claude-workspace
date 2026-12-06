#!/bin/sh
# install.sh [--links] [--prefix DIR] [--path] [--yes] [--no-rex] [--no-keys]
#            [--update | --uninstall]:
# install rex-claude-workspace. bootstrap.sh (the curl one-liner) clones the
# repo and runs this from the clone; it also works from any checkout.
# Starts by checking the prerequisites and reporting each: macOS (anything
# else is untested: continues only on a yes, or with --yes), zsh, python3, jq
# and git (missing ones, or a git/python3 that is there but does not run, such
# as the stubs on a Mac without the Xcode Command Line Tools, are an error,
# with how to install them), Rex (its version; warns when older than 1.0 or
# when the version cannot be read) and claude (warns when missing).
# Asks its questions, shows what it will do, and proceeds only on a yes.
# --yes, or a stdin that is not a terminal, takes the defaults without asking.
# Commands on PATH are optional: nothing needs them (the Rex palette actions
# and the claude panes run the commands by full path); they only let you type
# rproj, rtab, ... in a terminal. The installer shows which names are free
# (link.sh --check) and asks, default no, whether to link them; only on a yes
# does it ask for the bin directory (default ~/.local/bin) and, when a login
# shell does not have that on PATH, offer (default no) to add it to
# ~/.zprofile. --links says yes without asking; --prefix DIR implies it;
# --path says yes to the ~/.zprofile line (only when linking). With --yes and
# neither, nothing is linked and ~/.zprofile is not touched. Linking is done by
# link.sh, which never replaces a file or a link that is not its own.
# Asks for the projects root (one folder, the default home of new projects, so
# `rproj --create blog` means <root>/blog), with no default: an empty answer,
# --yes and a stdin that is not a terminal all leave it unset, and the installer
# says how to set it later and what happens without it. A folder that does not
# exist is created only after a yes, asked for; the root goes into the config
# file as RCW_PROJECTS_ROOT (quoted, so the shell that reads it takes it as is).
# Writes the config file (from examples/config, plus the choices made here) and
# a projects file with one `Home` project at $HOME, each only when absent. Idempotent.
# Wires Rex (a yes by default; --no-rex skips): appends a block between
# "rex-claude-workspace" marker comments to Rex's config file, $REX_CONFIG when
# that is set (as Rex itself reads it), else
# ${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua (created when absent). The
# block holds one line, the one that loads share/rex-actions.lua from this
# checkout, and it is the installer's: one that differs from what this version
# would write is replaced in place, after a yes, and also by --update, except
# when it loads the actions from another checkout that still exists (say a
# development clone next to the bootstrap clone): then --update leaves it
# alone and the installer asks, default no, whether to switch to this one.
# The block is only touched when the file has exactly one begin and one end
# marker, in that order; anything else is reported and left for you to fix.
# Key bindings are not in the block. On a fresh wiring the installer offers (a
# second yes by default; --no-keys skips) to add two default bindings after
# it, Ctrl+Cmd+O for the project picker and Ctrl+Cmd+T for the tab picker,
# each only when the file does not mention that key or that action anywhere
# outside comments already. From then on those lines are yours: change or
# delete them, no later install or update reads or writes a binding. A file
# that loads rex-actions.lua without the markers is left alone, saying so; a
# load line whose path does not exist is reported with the line it should be;
# a config path that is a dangling symlink is left alone, saying why. The
# result is checked with `rex config check <file>` (a failure is reported,
# never fatal). The installer does not run `rex config reload`: the running
# server keeps its config until you do, and the Rex app has to be restarted
# once before new actions show up in the palette; it says so when it changed
# the file. It checks that a login zsh (what the panes run) finds claude.
# --update is the update path (rupdate, bootstrap.sh on an existing install):
# no questions, refreshes the command links only where there are some already
# (link.sh --refresh: new commands get linked, links to removed ones are
# cleaned up, a moved checkout's links are repointed), brings an existing
# marked block in Rex's config file up to date (never adds one; --no-rex
# skips), and touches nothing else.
# --uninstall removes only symlinks that point into this checkout's bin/, the
# marked block in Rex's config file (--no-rex: Rex's config is left alone) and
# a default binding still exactly as the installer wrote it (other bindings of
# our actions are listed, not removed); the config and the projects file are
# left alone.

set -eu

here=$(cd "$(dirname "$0")" && pwd -P)
cfgdir="${XDG_CONFIG_HOME:-$HOME/.config}/rex-claude-workspace"
default_pfile="$cfgdir/projects"
prefix="$HOME/.local/bin"
prefix_given=0
links=0
links_given=0
pfile="${RCW_PROJECTS_FILE:-$default_pfile}"
proot=""
proot_new=0
uninstall=0
update=0
path_fix=0
path_ok=1
ask=1
zprofile="${ZDOTDIR:-$HOME}/.zprofile"
rexcfg="${REX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua}"
rex_wire=1
rex_bind=1
rex_changed=0
rex_key_o=0 rex_key_t=0 rex_act_o=0 rex_act_t=0 rex_add_o=1 rex_add_t=1
rex_begin='-- >>> rex-claude-workspace >>>'
rex_end='-- <<< rex-claude-workspace <<<'
cr=$(printf '\r')

. "$here/libexec/lib/version.sh"

usage() { echo "usage: install.sh [--links] [--prefix DIR] [--path] [--yes] [--no-rex] [--no-keys] [--update|--uninstall] | --version"; }
while [ $# -gt 0 ]; do
  case $1 in
    --prefix) [ $# -ge 2 ] || { echo "install.sh: --prefix needs a directory" >&2; exit 2; }
              prefix=$2; prefix_given=1; links=1; links_given=1; shift 2 ;;
    --links) links=1; links_given=1; shift ;;
    -y|--yes) ask=0; shift ;;
    --path) path_fix=1; shift ;;
    --no-rex) rex_wire=0; shift ;;
    --no-keys) rex_bind=0; shift ;;
    -V|--version) rcw_version "$here"; exit 0 ;;
    --update) update=1; ask=0; shift ;;
    --uninstall) uninstall=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
[ -t 0 ] || ask=0

# expand a leading ~ the way a shell would; read leaves it literal
untilde() {
  case $1 in
    "~") printf '%s' "$HOME" ;;
    "~/"*) printf '%s/%s' "$HOME" "${1#\~/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# abspath <path>: <path> with a leading ~ expanded, made absolute (from the
# current directory), without a trailing slash
abspath() {
  _a=$(untilde "$1")
  case $_a in /*) ;; *) _a="$(pwd)/$_a" ;; esac
  while :; do case $_a in */) [ "$_a" = / ] && break; _a=${_a%/} ;; *) break ;; esac; done
  # tidy up . and .. where the directory, or its parent, exists already
  if [ -d "$_a" ]; then _a=$(cd "$_a" && pwd)
  elif [ -d "$(dirname "$_a")" ]; then _a="$(cd "$(dirname "$_a")" && pwd)/$(basename "$_a")"
  fi
  printf '%s' "$_a"
}
prefix=$(abspath "$prefix")

# prompt <question> <default>: print the answer, or the default on an empty reply
prompt() {
  printf '%s [%s]: ' "$1" "$2" >&2
  read -r _p_reply || _p_reply=
  untilde "${_p_reply:-$2}"
}

# yesno <question> <default 0|1>: print 1 for yes, 0 for no
yesno() {
  if [ "$2" -eq 1 ]; then printf '%s [Y/n]: ' "$1" >&2; else printf '%s [y/N]: ' "$1" >&2; fi
  read -r _y_reply || _y_reply=
  case $_y_reply in
    [Yy]|[Yy][Ee][Ss]) echo 1 ;;
    [Nn]|[Nn][Oo]) echo 0 ;;
    *) echo "$2" ;;
  esac
}

# shq <string>: <string> as one shell word: as is when that is safe, else in
# single quotes ('\'' for a quote inside), so nothing in it is expanded
shq() {
  case $1 in
    ''|*[!A-Za-z0-9_./+,:@-]*) printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")" ;;
    *) printf '%s' "$1" ;;
  esac
}

# shpath <path>: <path> as one shell word for a file a shell sources, a
# leading $HOME kept symbolic (so the file still works if the home moves)
shpath() {
  case $1 in
    "$HOME") printf '"$HOME"' ;;
    "$HOME"/*) printf '"$HOME"/%s' "$(shq "${1#"$HOME"/}")" ;;
    *) shq "$1" ;;
  esac
}

# luastr <string>: <string> as a Lua string literal
luastr() { printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }

# on_login_path <dir>: whether a login zsh — what a new terminal runs — has
# <dir> on PATH. The installer's own PATH can say yes while a login shell
# says no, e.g. when ~/.zshrc adds it, which `zsh -lc` never reads.
on_login_path() {
  case ":$(zsh -lc 'printf %s "$PATH"' 2>/dev/null):" in
    *":$1:"*) return 0 ;;
  esac
  return 1
}

# lua_scan <mode> [<from> <to>]: read Rex's config file with Lua comments
# removed (--[[ ]] and --[==[ ]==] blocks, and -- to the end of a line outside
# a string; approximate, erring on the side of keeping text) and lines <from>
# to <to> (our block) left out. Mode "code" prints the lines that are left
# (one per line of the file); mode "strings" prints the contents of every
# string literal in them, one per line.
lua_scan() {
  awk -v mode="$1" -v sb="${2:-0}" -v se="${3:-0}" '
    function opener(s, p,   j) { # length of a long bracket [==[ at p, or 0
      j = p + 1
      while (substr(s, j, 1) == "=") j++
      return substr(s, j, 1) == "[" ? j - p + 1 : 0
    }
    function emit(s) { if (mode == "strings") print s }
    {
      line = $0; sub(/\r$/, "", line)
      if (sb > 0 && NR >= sb && NR <= se) { if (mode == "code") print ""; next }
      out = ""; i = 1; n = length(line); q = ""
      while (i <= n) {
        if (inlong) {
          k = index(substr(line, i), close_)
          if (k == 0) { if (longstr) { str = str substr(line, i) "\n"; out = out substr(line, i) }; break }
          if (longstr) { str = str substr(line, i, k - 1); out = out substr(line, i, k - 1) close_; emit(str) }
          i += k - 1 + length(close_); inlong = 0; continue
        }
        c = substr(line, i, 1)
        if (q != "") {
          if (c == "\\") { str = str substr(line, i, 2); out = out substr(line, i, 2); i += 2; continue }
          out = out c; i++
          if (c == q) { emit(str); q = "" } else str = str c
          continue
        }
        if (c == "-" && substr(line, i + 1, 1) == "-") {
          if (substr(line, i + 2, 1) == "[" && (L = opener(line, i + 2)) > 0) {
            inlong = 1; longstr = 0; close_ = "]" substr(line, i + 3, L - 2) "]"; i += 2 + L; continue
          }
          break
        }
        if (c == "\"" || c == "\047") { q = c; str = ""; out = out c; i++; continue }
        if (c == "[" && (L = opener(line, i)) > 0) {
          inlong = 1; longstr = 1; str = ""; close_ = "]" substr(line, i + 1, L - 2) "]"
          out = out substr(line, i, L); i += L; continue
        }
        out = out c; i++
      }
      if (mode == "code") print out
    }' "$rexcfg"
}

# rex_markers: count our marker lines (a trailing CR ignored). Sets rex_nb and
# rex_ne to the counts, rex_lb and rex_le to the first line of each, and
# rex_why to what is wrong with them ("" when there is exactly one block)
rex_markers() {
  set -- $(awk -v b="$rex_begin" -v e="$rex_end" '
    { l = $0; sub(/\r$/, "", l) }
    l == b { nb++; if (!lb) lb = NR }
    l == e { ne++; if (!le) le = NR }
    END { print nb + 0, ne + 0, lb + 0, le + 0 }' "$rexcfg")
  rex_nb=$1 rex_ne=$2 rex_lb=$3 rex_le=$4 rex_why=
  if [ "$rex_nb" -eq 1 ] && [ "$rex_ne" -eq 1 ]; then
    [ "$rex_lb" -lt "$rex_le" ] || rex_why="its end marker before its begin marker"
  elif [ "$rex_nb$rex_ne" != 00 ]; then
    rex_why="$(rex_count "$rex_nb" begin) and $(rex_count "$rex_ne" end) (there should be one of each)"
  fi
}

# rex_count <n> <begin|end>: "no end marker", "one begin marker", "2 end markers"
rex_count() {
  case $1 in
    0) echo "no $2 marker" ;;
    1) echo "one $2 marker" ;;
    *) echo "$1 $2 markers" ;;
  esac
}

# rex_state: what Rex's config file says about us. Sets rex_state to
#   absent   no file, or nothing of ours in it
#   dangling the config path is a symlink to a file that does not exist
#   marked   our marked block is there, as this version would write it
#   stale    our marked block is there and differs from what this version
#            writes (an older version, or a checkout that no longer exists)
#   foreign  our marked block is there and loads the actions from another
#            checkout that still exists (in rex_other)
#   broken   our markers are there, but not as exactly one block (rex_why)
#   loaded   it loads rex-actions.lua some other way, and the file it names
#            exists (or its path cannot be read: rex_path empty)
#   missing  it loads rex-actions.lua from a path that does not exist (in rex_path)
rex_state() {
  rex_state=absent rex_path= rex_other= rex_lb=0 rex_le=0 rex_why=
  if [ -L "$rexcfg" ] && [ ! -e "$rexcfg" ]; then rex_state=dangling; return 0; fi
  [ -f "$rexcfg" ] || { rex_conflicts; return 0; }
  rex_markers
  if [ "$rex_nb$rex_ne" != 00 ]; then
    if [ -n "$rex_why" ]; then rex_state=broken; return 0; fi
    rex_conflicts
    _r_have=$(awk -v b="$rex_lb" -v e="$rex_le" 'NR >= b && NR <= e { sub(/\r$/, ""); print }' "$rexcfg")
    if [ "$_r_have" = "$(rex_block)" ]; then rex_state=marked; return 0; fi
    rex_state=stale
    # the file the block loads, when it is a line as the installer writes it
    _r_f=$(printf '%s\n' "$_r_have" | sed -n 's/^dofile("\(.*\)")$/\1/p' | head -1 | sed 's/\\\(.\)/\1/g')
    if [ -n "$_r_f" ] && [ -e "$_r_f" ] &&
       [ "$(cd "$(dirname "$_r_f")" && pwd -P)" != "$here/share" ]; then
      rex_state=foreign rex_other=${_r_f%/share/rex-actions.lua}
    fi
    return 0
  fi
  rex_conflicts
  _r_line=$(lua_scan code | grep 'dofile.*rex-actions\.lua' | head -1) || _r_line=
  [ -n "$_r_line" ] || return 0
  # the path, when the line names it whole: dofile("<path>"), either quote,
  # or dofile(os.getenv("HOME") .. "<rest>"); anything else is not guessed
  _r_q="[\"']" _r_s='[[:space:]]*'
  rex_path=$(printf '%s\n' "$_r_line" |
    sed -n "s/.*dofile$_r_s($_r_s$_r_q\\([^\"']*rex-actions\\.lua\\)$_r_q$_r_s).*/\\1/p" | head -1)
  if [ -z "$rex_path" ]; then
    rex_path=$(printf '%s\n' "$_r_line" |
      sed -n "s/.*dofile$_r_s($_r_s""os\\.getenv($_r_s$_r_q""HOME$_r_q$_r_s)$_r_s\\.\\.$_r_s$_r_q\\([^\"']*rex-actions\\.lua\\)$_r_q$_r_s).*/\\1/p" | head -1)
    [ -z "$rex_path" ] || rex_path="$HOME$rex_path"
  fi
  if [ -n "$rex_path" ] && [ ! -e "$rex_path" ]; then rex_state=missing; else rex_state=loaded; fi
}

# rex_conflicts: whether the two default bindings offered on a fresh wiring
# can be added. Conservative rather than clever: outside comments and our
# block, a key counts as taken when any string literal in the file is that key
# (modifiers in any order; ctrl/control, cmd/command/super/meta/win and
# alt/opt/option are the same), and an action as bound when its name appears
# as a string literal at all. Sets rex_key_o/rex_key_t (key taken),
# rex_act_o/rex_act_t (action mentioned), each 0 or 1, and rex_add_o and
# rex_add_t to 1 when the default can be added.
rex_conflicts() {
  rex_key_o=0 rex_key_t=0 rex_act_o=0 rex_act_t=0 rex_add_o=1 rex_add_t=1
  [ -f "$rexcfg" ] || return 0
  set -- $(lua_scan strings "$rex_lb" "$rex_le" | awk '
    function norm(k,  n, a, i, j, t, s) {
      k = tolower(k); gsub(/[[:space:]]/, "", k)
      n = split(k, a, /[-+]/)
      for (i = 1; i <= n; i++) {
        if (a[i] == "control") a[i] = "ctrl"
        else if (a[i] == "command" || a[i] == "super" || a[i] == "meta" || a[i] == "win") a[i] = "cmd"
        else if (a[i] == "opt" || a[i] == "option") a[i] = "alt"
      }
      for (i = 2; i <= n; i++) for (j = i; j > 1 && a[j-1] > a[j]; j--) { t = a[j]; a[j] = a[j-1]; a[j-1] = t }
      s = a[1]; for (i = 2; i <= n; i++) s = s "+" a[i]
      return s
    }
    { k = norm($0) }
    k == "cmd+ctrl+o" { ko = 1 }
    k == "cmd+ctrl+t" { kt = 1 }
    $0 == "project_toggle" { ao = 1 }
    $0 == "project_tab_toggle" { at = 1 }
    END { print ko + 0, kt + 0, ao + 0, at + 0 }')
  rex_key_o=$1 rex_key_t=$2 rex_act_o=$3 rex_act_t=$4
  [ "$rex_key_o$rex_act_o" = 00 ] || rex_add_o=0
  [ "$rex_key_t$rex_act_t" = 00 ] || rex_add_t=0
}

# rex_keys: the default bindings that can be added, for messages
rex_keys() {
  if [ "$rex_add_o" -eq 1 ] && [ "$rex_add_t" -eq 1 ]; then echo "Ctrl+Cmd+O for the project picker and Ctrl+Cmd+T for the tab picker"
  elif [ "$rex_add_o" -eq 1 ]; then echo "Ctrl+Cmd+O for the project picker"
  elif [ "$rex_add_t" -eq 1 ]; then echo "Ctrl+Cmd+T for the tab picker"
  fi
}

# rex_conflict_notes: say why a default binding is not offered
rex_conflict_notes() {
  if [ "$rex_act_o" -eq 1 ]; then echo "  \"project_toggle\" (the project picker) is already used in $rexcfg; no default key is added for it."
  elif [ "$rex_key_o" -eq 1 ]; then echo "  Ctrl+Cmd+O is already used in $rexcfg, so it is left as it is. For the project picker, bind a key there: rex.bind(\"<key>\", \"project_toggle\")"; fi
  if [ "$rex_act_t" -eq 1 ]; then echo "  \"project_tab_toggle\" (the tab picker) is already used in $rexcfg; no default key is added for it."
  elif [ "$rex_key_t" -eq 1 ]; then echo "  Ctrl+Cmd+T is already used in $rexcfg, so it is left as it is. For the tab picker, bind a key there: rex.bind(\"<key>\", \"project_tab_toggle\")"; fi
  return 0
}

rex_bind_o='rex.bind("ctrl+cmd+o", "project_toggle")'
rex_bind_t='rex.bind("ctrl+cmd+t", "project_tab_toggle")'

# rex_load_line: the line that loads the actions from this checkout
rex_load_line() { printf 'dofile(%s)\n' "$(luastr "$here/share/rex-actions.lua")"; }

# rex_block: the text of our block in Rex's config file. Key bindings are not
# part of it: they are the user's
rex_block() {
  printf '%s\n' "$rex_begin"
  rex_load_line
  printf '%s\n' "$rex_end"
}

# rex_eol: "\r" when Rex's config file has CRLF line endings, so the lines
# added to it match the rest; else empty
rex_eol() {
  if [ -f "$rexcfg" ] && head -n 1 "$rexcfg" | grep -q "$cr\$"; then printf '\r'; fi
}

# rex_refresh: replace our marked block (lines rex_lb to rex_le), in place,
# with this version's. Any other line found inside the old block (a binding,
# from when the block held them, or one the user put there) is kept, moved to
# just after it. The other lines of the file are copied as they are.
rex_refresh() {
  _r_tmp=$(mktemp); _r_new=$(mktemp)
  rex_block | awk -v e="$(rex_eol)" '{ print $0 e }' > "$_r_new"
  awk -v b="$rex_lb" -v e="$rex_le" -v f="$_r_new" '
    NR == b { n = 0; while ((getline l < f) > 0) print l; next }
    NR == e { for (i = 1; i <= n; i++) print keep[i]; next }
    NR > b && NR < e { l = $0; sub(/\r$/, "", l); if (l !~ /dofile\(.*rex-actions\.lua/ && l !~ /^[[:space:]]*$/) keep[++n] = $0; next }
    { print }' "$rexcfg" > "$_r_tmp"
  cat "$_r_tmp" > "$rexcfg"   # not mv: the file may be a symlink
  rm -f "$_r_tmp" "$_r_new"
  rex_changed=1
  echo "updated the rex-claude-workspace block in $rexcfg (key bindings are not touched)"
}

# rex_wire_up: carry out the plan made from rex_state (only called for absent):
# the block, then the default bindings that were agreed to and can be added
rex_wire_up() {
  mkdir -p "$(dirname "$rexcfg")"
  _r_e=$(rex_eol)
  if [ -s "$rexcfg" ]; then
    [ -z "$(tail -c1 "$rexcfg")" ] || printf '%s\n' "$_r_e" >> "$rexcfg"
    printf '%s\n' "$_r_e" >> "$rexcfg"
  fi
  rex_block | awk -v e="$_r_e" '{ print $0 e }' >> "$rexcfg"
  rex_changed=1
  echo "added the rex-claude-workspace block to $rexcfg"
  rex_added_o=0 rex_added_t=0
  if [ "$rex_bind" -eq 1 ]; then
    [ "$rex_add_o" -eq 0 ] || { printf '%s%s\n' "$rex_bind_o" "$_r_e" >> "$rexcfg"; rex_added_o=1; }
    [ "$rex_add_t" -eq 0 ] || { printf '%s%s\n' "$rex_bind_t" "$_r_e" >> "$rexcfg"; rex_added_t=1; }
    case "$rex_added_o$rex_added_t" in
      11) echo "added the default key bindings after it; they are yours to change or remove" ;;
      10|01) echo "added a default key binding after it; it is yours to change or remove" ;;
    esac
    rex_conflict_notes
  else
    echo "no key bindings added. To bind the pickers, add to $rexcfg:"
    echo "    rex.bind(\"<key>\", \"project_toggle\")      -- project picker"
    echo "    rex.bind(\"<key>\", \"project_tab_toggle\")  -- tab picker"
  fi
}

# rex_check: `rex config check` on the file, reporting a failure without
# aborting, then what is left to do by hand when the file was changed
rex_check() {
  [ -f "$rexcfg" ] || return 0
  if command -v rex >/dev/null 2>&1; then
    if _r_out=$(rex config check "$rexcfg" 2>&1); then
      echo "rex config check: ok ($rexcfg)"
    else
      echo "warning: rex config check reports a problem with $rexcfg:" >&2
      # the report is long; the problem is in its error and warning lines
      { printf '%s\n' "$_r_out" | grep -iE 'error|warning' || printf '%s\n' "$_r_out"; } | sed 's/^/    /' >&2
    fi
  else
    echo "rex is not installed, so $rexcfg could not be checked (rex config check)"
  fi
  [ "$rex_changed" -eq 1 ] || return 0
  echo "To use the actions: run \`rex config reload\`, then restart the Rex app once (a new action"
  echo "appears in its command palette only after a restart)."
  [ "${rex_added_o:-0}" -eq 0 ] || echo "  Ctrl+Cmd+O opens the project picker."
  [ "${rex_added_t:-0}" -eq 0 ] || echo "  Ctrl+Cmd+T opens the tab picker."
  return 0
}

# rex_left_alone: say why Rex's config file is left as it is, for the states
# where nothing is written (dangling, broken)
rex_left_alone() {
  case $rex_state in
    dangling)
      echo "Rex: $rexcfg is a symlink to $(readlink "$rexcfg"), which does not exist; left unchanged."
      echo "  Create the file it points to (or replace the link with a file) and run the installer again." ;;
    broken)
      echo "Rex: $rexcfg has $rex_why; left unchanged."
      echo "  Fix the lines '$rex_begin' and '$rex_end' there by hand (one of each, around"
      echo "  the line that loads rex-actions.lua, or none) and run the installer again." ;;
  esac
}

# rex_unwire: remove our marked block (and the blank line before it) from Rex's
# config file, and a default binding that is still exactly the line the
# installer wrote. Other bindings of our actions are the user's: listed, kept.
rex_unwire() {
  rex_state
  case $rex_state in
    dangling|broken) rex_left_alone; return 0 ;;
    marked|stale|foreign) ;;
    *) echo "no rex-claude-workspace block in $rexcfg"; return 0 ;;
  esac
  if [ "$rex_state" = foreign ]; then
    echo "the rex-claude-workspace block in $rexcfg loads the actions from $rex_other, not from here; left alone"
    return 0
  fi
  _r_nb=$(awk -v o="$rex_bind_o" -v t="$rex_bind_t" '{ sub(/\r$/, "") } $0 == o || $0 == t { n++ } END { print n + 0 }' "$rexcfg")
  _r_tmp=$(mktemp)
  awk -v b="$rex_lb" -v e="$rex_le" -v o="$rex_bind_o" -v t="$rex_bind_t" '
    { l = $0; sub(/\r$/, "", l) }
    NR == b { pend = 0; next }
    NR > b && NR <= e { next }
    l == o || l == t { next }
    { if (pend) print held; pend = (l == ""); held = $0; if (!pend) print }
    END { if (pend) print held }' "$rexcfg" > "$_r_tmp"
  cat "$_r_tmp" > "$rexcfg"   # not mv: the file may be a symlink
  rm -f "$_r_tmp"
  if [ "$_r_nb" -gt 0 ]; then
    echo "removed the rex-claude-workspace block and the default key bindings from $rexcfg (run \`rex config reload\` to apply)"
  else
    echo "removed the rex-claude-workspace block from $rexcfg (run \`rex config reload\` to apply)"
  fi
  _r_left=$(grep -n 'rex\.bind(.*"project_[a-z_]*"' "$rexcfg" | grep -v '^[0-9]*:[[:space:]]*--') || _r_left=
  if [ -n "$_r_left" ]; then
    echo "these bindings in $rexcfg name actions that are gone now; remove them yourself:"
    printf '%s\n' "$_r_left" | sed 's/^/    line /'
  fi
}

# path_line: the ~/.zprofile line that puts $prefix on PATH, $HOME kept symbolic
path_line() { printf 'export PATH=%s:"$PATH"' "$(shpath "$prefix")"; }

# finish: put $prefix on the login PATH if agreed, then say what is still
# missing: the PATH line for typing the commands, claude for the panes
finish() {
  if [ "$links" -eq 1 ] && [ "$path_ok" -eq 0 ]; then
    if [ "$path_fix" -eq 1 ]; then
      printf '\n# rex-claude-workspace: its commands, for typing them in a terminal\n%s\n' "$(path_line)" >> "$zprofile"
      echo "added $prefix to PATH in $zprofile (open a new terminal to use it)"
    else
      echo
      echo "To type the commands in a terminal, add $prefix to PATH: append to $zprofile"
      echo "    $(path_line)"
      echo "then open a new terminal."
    fi
  fi
  if ! zsh -lc 'command -v claude' >/dev/null 2>&1; then
    echo
    echo "Before the claude panes will start: put claude on PATH for login shells ($zprofile);"
    echo "a login zsh cannot find it. Then open a new terminal."
  fi
}

# not_linked: how to run the commands without links
not_linked() {
  echo
  echo "The commands are not linked onto PATH (the Rex palette and keys do not need them)."
  echo "Run them by full path, e.g. $here/bin/rproj, or run $here/link.sh later to link them."
}

confirm() {
  [ "$ask" -eq 1 ] || return 0
  printf '\nProceed? [y/N] ' >&2
  read -r _c_reply || _c_reply=
  case $_c_reply in
    [Yy]|[Yy][Ee][Ss]) return 0 ;;
    *) echo "Nothing changed." >&2; exit 1 ;;
  esac
}

if [ "$uninstall" -eq 1 ]; then
  if [ "$ask" -eq 1 ]; then prefix=$(abspath "$(prompt "Bin directory to remove links from" "$prefix")"); fi
  echo
  echo "Will remove the symlinks in $prefix that point into $here/bin"
  if [ "$rex_wire" -eq 0 ]; then
    echo "and leave $rexcfg alone (--no-rex)."
  else
    rex_state
    case $rex_state in
      marked|stale) echo "and the rex-claude-workspace block from $rexcfg, with the default key bindings there that are unchanged." ;;
      foreign) echo "and leave $rexcfg alone: its block loads the actions from $rex_other." ;;
      dangling|broken) echo "and leave $rexcfg alone (see below)." ;;
      *) echo "($rexcfg has no rex-claude-workspace block)." ;;
    esac
  fi
  confirm
  sh "$here/link.sh" --remove --prefix "$prefix"
  [ "$rex_wire" -eq 0 ] || rex_unwire
  echo "the code itself stays in $here; delete it to remove it too"
  exit 0
fi

# prerequisites. Each is reported; everything that is missing and needed is
# collected and ends the run before anything is changed.
note() { printf '  %-5s %s\n' "$1" "$2"; }

# runs <cmd>: whether <cmd> actually runs, quietly. On a Mac without the
# Xcode Command Line Tools /usr/bin/git and /usr/bin/python3 are stubs that
# only offer to install them (in a dialog), so those are not even tried then.
runs() {
  case $(command -v "$1") in
    /usr/bin/git|/usr/bin/python3)
      [ "$(uname -s)" != Darwin ] || xcode-select -p >/dev/null 2>&1 || return 1 ;;
  esac
  case $1 in
    git) git --version >/dev/null 2>&1 ;;
    python3) python3 -c 1 >/dev/null 2>&1 ;;
    *) return 0 ;;
  esac
}

echo "$(rcw_version "$here") — checking prerequisites"
_errors=0

if [ "$(uname -s)" = Darwin ]; then
  note ok "macOS $(sw_vers -productVersion 2>/dev/null)"
else
  note WARN "$(uname -s): rex-claude-workspace is only tested on macOS (Rex itself is a macOS app)"
  if [ "$ask" -eq 1 ]; then
    [ "$(yesno "Continue anyway?" 0)" -eq 1 ] || { echo "Nothing changed." >&2; exit 1; }
  fi
fi

# the scripts are zsh, claude_create_or_resume needs python3, every Rex
# answer is parsed with jq, and updates use git
for cmd in zsh python3 jq git; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    case $cmd in
      jq) _hint="brew install jq" ;;
      zsh) _hint="brew install zsh" ;;
      *) _hint="xcode-select --install   (or: brew install $cmd)" ;;
    esac
    note ERROR "$cmd not found; install it with: $_hint"
    _errors=1
  elif ! runs "$cmd"; then
    note ERROR "$cmd found ($(command -v "$cmd")) but does not run (install the Xcode Command Line Tools: xcode-select --install)"
    _errors=1
  else
    note ok "$cmd ($(command -v "$cmd"))"
  fi
done

if command -v rex >/dev/null 2>&1; then
  # `rex version` prints "rex 1.0.1" first; the app's own version is in `rex client ls`
  _rexv=$(rex version 2>/dev/null | sed -n 's/^[Rr]ex \([0-9][0-9.]*\).*/\1/p' | head -1) || _rexv=
  [ -n "$_rexv" ] ||
    _rexv=$(rex --autostart=false client ls 2>/dev/null | sed -n 's/.*Rex \([0-9][0-9.]*\).*/\1/p' | head -1) || _rexv=
  case $_rexv in
    "") note WARN "rex found ($(command -v rex)) but its version could not be read; developed against Rex 1.0" ;;
    0.*) note WARN "rex $_rexv is older than 1.0, which this was developed against; it may not work" ;;
    *) note ok "rex $_rexv" ;;
  esac
else
  note WARN "rex not found on PATH; install Rex (rex.app) before running rstart"
fi
if command -v claude >/dev/null 2>&1; then
  note ok "claude ($(command -v claude))"
else
  note WARN "claude not found on PATH; install Claude Code before opening a project"
fi
[ "$_errors" -eq 0 ] || { echo "install.sh: install what is marked ERROR above and run again" >&2; exit 1; }
echo

if [ "$update" -eq 1 ]; then
  # links only where there are some already: an update never creates them
  if [ "$prefix_given" -eq 1 ]; then
    sh "$here/link.sh" --refresh --prefix "$prefix"
  else
    sh "$here/link.sh" --refresh
  fi
  # a block of ours that this version would write differently is brought up
  # to date, unless it belongs to another checkout that still exists
  if [ "$rex_wire" -eq 1 ]; then
    rex_state
    case $rex_state in
      stale)
        rex_refresh
        echo "  run \`rex config reload\` to apply (and restart the Rex app once if an action is new)" ;;
      dangling|broken) rex_left_alone ;;
    esac
  fi
  finish
  exit 0
fi

if [ "$ask" -eq 1 ]; then
  echo "rex-claude-workspace installer — press Enter to accept a default."
  echo
  if [ "$links_given" -eq 0 ]; then
    sh "$here/link.sh" --check --prefix "$prefix"
    links=$(yesno "Make the commands available in your terminal (rproj, rtab, ...)? Not needed for the Rex palette or keys; they only let you type the commands." 0)
  fi
  if [ "$links" -eq 1 ] && [ "$prefix_given" -eq 0 ]; then
    prefix=$(abspath "$(prompt "Bin directory for the commands" "$prefix")")
  fi
  if [ "$links" -eq 1 ]; then
    if on_login_path "$prefix"; then path_ok=1; else path_ok=0; fi
    [ "$path_ok" -eq 1 ] || [ "$path_fix" -eq 1 ] ||
      path_fix=$(yesno "$prefix is not on a login shell's PATH. Add it to $zprofile?" 0)
  fi
  # the projects root has no default: nothing is guessed for you
  printf 'Projects root: the one folder your projects live in, so `rproj --create blog` makes <root>/blog [none]: ' >&2
  read -r proot || proot=
elif [ "$links" -eq 1 ]; then
  if on_login_path "$prefix"; then path_ok=1; else path_ok=0; fi
fi

# Rex's config: only a file with nothing of ours in it gets the block
rex_state
if [ "$rex_wire" -eq 1 ] && [ "$rex_state" = absent ] && [ "$ask" -eq 1 ]; then
  rex_wire=$(yesno "Add the project actions to Rex's command palette (a block of three lines at the end of $rexcfg)?" 1)
  if [ "$rex_wire" -eq 1 ] && [ "$rex_bind" -eq 1 ] && [ -n "$(rex_keys)" ]; then
    rex_bind=$(yesno "Also bind $(rex_keys)? You can change them in that file at any time" 1)
  fi
fi
rex_refresh_ok=1
if [ "$rex_wire" -eq 1 ] && [ "$rex_state" = stale ] && [ "$ask" -eq 1 ]; then
  rex_refresh_ok=$(yesno "The rex-claude-workspace block in $rexcfg differs from this version's. Update it?" 1)
fi
# another checkout's block that still works: only switched on an explicit yes
if [ "$rex_state" = foreign ]; then
  rex_refresh_ok=0
  if [ "$rex_wire" -eq 1 ] && [ "$ask" -eq 1 ]; then
    rex_refresh_ok=$(yesno "Rex loads the actions from $rex_other. Switch to this one?" 0)
  fi
fi

# the projects root: unset unless a full path was entered (also unset with --yes
# or without a terminal, which only take defaults, and there is none); one that
# does not exist is created only on a yes, asked here
proot=$(untilde "$proot")
proot=${proot%/}
if [ -n "$proot" ]; then
  case $proot in
    /*) ;;
    *) echo "the projects root must be a full path (or start with ~): '$proot' ignored, none set" >&2; proot="" ;;
  esac
fi
if [ -n "$proot" ] && [ ! -d "$proot" ]; then
  if [ "$ask" -eq 1 ] && [ "$(yesno "$proot does not exist. Create it?" 0)" -eq 1 ]; then
    proot_new=1
  else
    echo "$proot does not exist and will not be created: no projects root set" >&2
    proot=""
  fi
fi

echo
echo "Install plan:"
if [ "$links" -eq 1 ]; then
  echo "  commands  link into $prefix (never replacing an existing file or foreign link)"
  [ "$path_ok" -eq 1 ] || [ "$path_fix" -eq 0 ] || echo "  path      add $prefix to PATH in $zprofile"
else
  echo "  commands  not linked onto PATH (run them as $here/bin/<command>)"
fi
if [ -e "$pfile" ]; then
  echo "  projects  keep existing $pfile"
else
  echo "  projects  create $pfile (one Home project at \$HOME)"
fi
if [ -e "$cfgdir/config" ]; then
  echo "  config    keep existing $cfgdir/config"
else
  echo "  config    create $cfgdir/config"
fi
if [ -z "$proot" ]; then
  echo "  root      no projects root set (see the end)"
elif [ "$proot_new" -eq 1 ]; then
  echo "  root      projects root $proot, created now"
else
  echo "  root      projects root $proot"
fi
if [ "$rex_wire" -eq 0 ]; then
  echo "  rex       leave $rexcfg alone"
else
  case $rex_state in
    marked) echo "  rex       keep the existing rex-claude-workspace block in $rexcfg" ;;
    stale) if [ "$rex_refresh_ok" -eq 1 ]; then echo "  rex       update the rex-claude-workspace block in $rexcfg (key bindings are not touched)"
           else echo "  rex       keep the rex-claude-workspace block in $rexcfg as it is"; fi ;;
    foreign) if [ "$rex_refresh_ok" -eq 1 ]; then echo "  rex       switch the rex-claude-workspace block in $rexcfg to this checkout"
             else echo "  rex       keep $rexcfg loading the actions from $rex_other"; fi ;;
    dangling) echo "  rex       keep $rexcfg; it is a link to a file that does not exist (see below)" ;;
    broken) echo "  rex       keep $rexcfg; its rex-claude-workspace markers are not one block (see below)" ;;
    loaded) echo "  rex       keep $rexcfg: it already loads rex-actions.lua" ;;
    missing) echo "  rex       keep $rexcfg; its rex-actions.lua path does not exist (fix printed below)" ;;
    *) echo "  rex       append the block that loads rex-actions.lua to $rexcfg"
       if [ "$rex_bind" -eq 1 ] && [ -n "$(rex_keys)" ]; then echo "  keys      bind $(rex_keys)"
       else echo "  keys      no key bindings added"; fi ;;
  esac
fi
confirm
echo

if [ "$links" -eq 1 ]; then
  sh "$here/link.sh" --no-path-note --prefix "$prefix"
fi

if [ -e "$pfile" ]; then
  echo "kept existing projects file $pfile"
else
  mkdir -p "$(dirname "$pfile")"
  printf 'on  Home = ~\n' > "$pfile"
  echo "installed projects file $pfile (one Home project; add projects with rproj --create)"
fi

# the settings that differ from the defaults, as config-file lines (zsh
# sources the file, so each value is quoted)
settings=""
[ "$pfile" = "$default_pfile" ] || settings=": \${RCW_PROJECTS_FILE:=$(shpath "$pfile")}"
if [ -n "$proot" ]; then
  [ "$proot_new" -eq 0 ] || { mkdir -p "$proot" && echo "created $proot"; }
  settings="$settings${settings:+
}RCW_PROJECTS_ROOT=$(shpath "$proot")"
fi

if [ -e "$cfgdir/config" ]; then
  echo "kept existing config $cfgdir/config"
  if [ -n "$settings" ]; then
    echo "  add these lines to it for the choices above:"
    printf '%s\n' "$settings" | sed 's/^/    /'
  fi
else
  mkdir -p "$cfgdir"
  {
    cat "$here/examples/config"
    if [ -n "$settings" ]; then
      printf '\n# Set by install.sh\n%s\n' "$settings"
    fi
  } > "$cfgdir/config"
  echo "installed config $cfgdir/config"
fi

if [ -z "$proot" ]; then
  echo
  echo "No projects root is set (there is no default). To set one, add a line like this to"
  echo "$cfgdir/config:"
  echo "    RCW_PROJECTS_ROOT=~/code"
  echo "Without it, a project created by name alone (rproj --create blog) is refused unless a folder"
  echo "of that name already exists in one of RCW_PROJECT_DIRS; give a path instead."
fi

if [ "$rex_wire" -eq 1 ]; then
  echo
  case $rex_state in
    marked) echo "Rex: $rexcfg already has the rex-claude-workspace block; left unchanged." ;;
    stale) if [ "$rex_refresh_ok" -eq 1 ]; then rex_refresh
           else echo "Rex: the rex-claude-workspace block in $rexcfg was left as it is."; fi ;;
    foreign) if [ "$rex_refresh_ok" -eq 1 ]; then rex_refresh
             else echo "Rex: $rexcfg loads the actions from $rex_other; left unchanged."
                  [ "$ask" -eq 1 ] || echo "  To switch it to this checkout, run $here/install.sh in a terminal, without --yes."; fi ;;
    dangling|broken) rex_left_alone ;;
    loaded)
      if [ -n "$rex_path" ]; then echo "Rex: $rexcfg already loads rex-actions.lua (from $rex_path); left unchanged."
      else echo "Rex: $rexcfg already loads rex-actions.lua (from a path the installer cannot read off the line); left unchanged."; fi ;;
    missing)
      echo "Rex: $rexcfg loads rex-actions.lua from $rex_path, which does not exist; left unchanged."
      echo "  The line should be:"
      echo "    $(rex_load_line)" ;;
    *) rex_wire_up ;;
  esac
  case $rex_state in dangling|broken) ;; *) rex_check ;; esac
fi

[ "$links" -eq 1 ] || not_linked
finish
