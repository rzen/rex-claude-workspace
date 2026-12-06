# rcw.zsh — shared code of rproj, rtab, rstart and rstop. Each project is its own Rex
# session, labelled with the project's name; a project is open exactly when a
# session with that label exists. Source it from a zsh script
# after setting two variables at the script's top level (inside a function $0
# is the function's name, and in a sourced file it is this file, so the caller
# captures them):
#   _rcw_root   the repo root, i.e. ${0:A:h:h} of a script in bin/
#   _rcw_prog   the command's name, the prefix of every message (rproj: ...)
# It defines functions plus the settings (and the awk text the file rewrites
# start with) and nothing else.
#
# Settings come from ${XDG_CONFIG_HOME:-$HOME/.config}/rex-claude-workspace/config
# (see examples/config); an environment variable already set wins over it (the
# config file is sourced, and every exported RCW_* scalar is put back after it):
#   RCW_PROJECTS_FILE  the projects file, the source of truth (default <configdir>/projects)
#   RCW_PROJECTS_ROOT  the projects root: the one directory where a project's folder
#                      goes by default, so `rproj --create blog` means
#                      <projects root>/blog (default: none, there is no guess).
#                      Not to be confused with a project's own root, the
#                      `= <dir>` of a project of tabs' header
#   RCW_PROJECT_DIRS   zsh array of further dirs where an existing folder of that
#                      name is looked for by rproj --create (default none)
#   RCW_LAYOUT         the default layout, the name of a pane template file
#                      `<name>.layout` in <configdir>/layouts/ or share/layouts/
#                      (default main-shell); projects and tabs can name another
#                      in the projects file
#   RCW_CLAUDE_ARGS    zsh array of extra args for every claude pane (default none)
#   RCW_ROLE_ARGS      zsh array of pairs, a template role and the extra args for
#                      claude panes of that role, after RCW_CLAUDE_ARGS:
#                      (Watch "--model sonnet") (default none)
# Not a setting, a test hook: RCW_HELPER replaces the helper that claude panes
# run (default libexec/claude_create_or_resume), so the panes can be exercised
# without starting a real claude. Likewise RCW_CLAUDE_PROJECTS replaces
# ~/.claude/projects, the directory of Claude Code's transcripts, which
# rproj --claude-name retitles, so tests never touch real conversations.

# no_glob_subst: a value from a parameter (a name typed by the user, a Rex label)
# is never a pattern in [[ == ]], case or ${x#...}, even if a startup file set
# the option. Subscript flags are another matter: those always take the
# `e` flag, (Ie), (re), so a label like `zz*` matches only itself.
setopt extended_glob no_glob_subst

. ${_rcw_root}/libexec/lib/version.sh   # rcw_version, for the --version flags

_rcw_cfg=${XDG_CONFIG_HOME:-$HOME/.config}/rex-claude-workspace
# the config's plain assignments would overwrite the environment: remember every
# exported RCW_* scalar and put it back afterwards (arrays cannot come from the
# environment, so a setting the config makes an array stays the config's)
typeset -gA _rcw_envkeep
for _rcw_v in ${(k)parameters[(I)RCW_*]}; do
  [[ ${parameters[$_rcw_v]} == scalar*-export* ]] && _rcw_envkeep[$_rcw_v]=${(P)_rcw_v}
done
[[ -r $_rcw_cfg/config ]] && . $_rcw_cfg/config
for _rcw_v in ${(k)_rcw_envkeep}; do
  [[ ${parameters[$_rcw_v]} == scalar* ]] && typeset -gx "$_rcw_v=$_rcw_envkeep[$_rcw_v]"
done
unset _rcw_v
: ${RCW_PROJECTS_FILE:=$_rcw_cfg/projects}
: ${RCW_HELPER:=$_rcw_root/libexec/claude_create_or_resume}
: ${RCW_CLAUDE_PROJECTS:=$HOME/.claude/projects}

# _rcw_need: the commands everything below shells out to.
_rcw_need() {
  local c
  for c in rex jq; do
    command -v $c >/dev/null 2>&1 || { print -ru2 "$_rcw_prog: needs $c on PATH"; return 1 }
  done
}

# _rcw_checkname <name>: a project name becomes a Rex session label and (unless
# the projects file gives a project a separate Claude name, which is checked by
# this too) the label of the project's template window and half of every pane
# label and Claude session name, and sits in the projects file in front of a
# " = " separator, so keep it to plain characters that need no escaping
# anywhere.
_rcw_checkname() {
  if [[ $1 != [A-Za-z0-9]* || $1 == *[^A-Za-z0-9._\ -]* ]]; then
    print -ru2 "$_rcw_prog: '$1' must start alphanumeric and use only letters, digits, space . _ -"
    return 1
  fi
}

# _rcw_checklayout <name>: a layout name is the stem of a `<name>.layout` file
# and sits in square brackets in the projects file.
_rcw_checklayout() {
  if [[ -z $1 || $1 == *[^A-Za-z0-9._-]* ]]; then
    print -ru2 "$_rcw_prog: layout name '$1' must use only letters, digits . _ -"
    return 1
  fi
}

# _rcw_projects_root: print the projects root, ~ expanded and without a trailing
# slash: RCW_PROJECTS_ROOT, or nothing when it is not set. Fails, saying so,
# when it is not a full path (or ~, ~/...): a relative one would mean a
# different folder in every directory a command runs in.
_rcw_projects_root() {
  local d=$RCW_PROJECTS_ROOT
  [[ -n $d ]] || return 0
  d=$(_rcw_untilde "$d")
  if [[ $d != /* ]]; then
    print -ru2 "$_rcw_prog: RCW_PROJECTS_ROOT is '$RCW_PROJECTS_ROOT', which is not a full path; set it to one (or to ~/...) in ${_rcw_cfg/#$HOME/~}/config or the environment"
    return 1
  fi
  [[ $d == /?*/ ]] && d=${d%%/#}
  print -r -- $d
}

# _rcw_checkpath <path as it will be written> <single|tab|root>: fail, saying
# why, when the projects file could not hold that path as it is: it would be
# read back as something else. Every line is one line (no newline or carriage
# return); the text after " = " is trimmed, so it cannot start or end with
# whitespace; and a project's one line that ends in ':' reads as a group's
# header (a tab's path or a group's root may end in ':', the header's own
# colon comes after it).
_rcw_checkpath() {
  local why=
  if [[ $1 == *[$'\n\r']* ]]; then
    why="it contains a line break"
  elif [[ $1 == [[:space:]]* || $1 == *[[:space:]] ]]; then
    why="it starts or ends with whitespace, which the projects file trims"
  elif [[ $2 == single && $1 == *: ]]; then
    why="a project's line ending in ':' reads as the header of a project of tabs"
  fi
  [[ -z $why ]] && return 0
  print -ru2 "$_rcw_prog: cannot write the folder '$1' into the projects file: $why; rename the folder, or use a symlink to it with a plain name"
  return 1
}

# _rcw_resolve_dir <default name> <given> <under>: decide which folder a new
# project (or tab) gets, into the caller's r_dir (absolute), r_state (exists or
# new: nothing is created here) and r_how (what decided: projects-root,
# project-dirs, project-root or given). Fails, saying why, when no folder can be
# made of it.
#   <given> empty         the default name is used as a simple name
#   a simple name         (no /, not starting with ~ or .) the first existing of
#                         <projects root>/<name>, then <dir>/<name> for each of
#                         RCW_PROJECT_DIRS; failing that <projects root>/<name>,
#                         to be created; with no projects root, refused. When
#                         <under> (a project's root) is given, <under>/<name>.
#   anything else         a path: ~ expanded, a relative one against the current
#                         directory; it is created if it is not there
# It never falls back to the current directory.
_rcw_resolve_dir() {
  local name=$1 given=$2 under=$3 root d
  r_dir= r_state= r_how=
  [[ -n $given ]] || given=$name
  if [[ $given != */* && $given != [~.]* ]]; then
    if [[ -n $under ]]; then
      r_dir=${under%/}/$given r_how=project-root
    else
      root=$(_rcw_projects_root) || return 1
      if [[ -n $root && -d $root/$given ]]; then
        r_dir=$root/$given r_how=projects-root
      else
        for d in $RCW_PROJECT_DIRS; do
          d=$(_rcw_untilde "$d")
          [[ -d ${d%/}/$given ]] && { r_dir=${d%/}/$given r_how=project-dirs; break }
        done
      fi
      if [[ -z $r_dir ]]; then
        if [[ -n $root ]]; then
          r_dir=$root/$given r_how=projects-root
        else
          print -ru2 "$_rcw_prog: no folder named '$given' exists, and there is no projects root to make it in; give a path (rproj ... <path>) or set RCW_PROJECTS_ROOT in the config file"
          return 1
        fi
      fi
    fi
  else
    r_dir=$(_rcw_untilde "$given")
    r_dir=${r_dir:a}       # :a not :A — absolute, but keep symlinks as written
    r_how=given
  fi
  [[ $r_dir == /?*/ ]] && r_dir=${r_dir%%/#}
  if [[ -d $r_dir ]]; then
    r_state=exists
  elif [[ -e $r_dir ]]; then
    print -ru2 "$_rcw_prog: $r_dir exists and is not a directory"
    return 1
  else
    r_state=new
  fi
}

# _rcw_tilde <path> / _rcw_untilde <path>: the projects file writes a path under
# $HOME with a leading ~, and a leading ~ is expanded when it is read.
_rcw_tilde() {
  if [[ $1 == "$HOME" ]]; then
    print -r -- '~'
  elif [[ $1 == "$HOME"/* ]]; then
    print -r -- "~/${1#"$HOME"/}"
  else
    print -r -- "$1"
  fi
}
_rcw_untilde() {
  if [[ $1 == '~' ]]; then
    print -r -- "$HOME"
  elif [[ $1 == '~/'* ]]; then
    print -r -- "$HOME/${1#\~/}"
  else
    print -r -- "$1"
  fi
}

# _rcw_split_entry <text> <line number> <whole line>: split "<name>
# [(<claude name>)] [<layout>] = <cwd>", the part of a project's line (or of a
# tab's line in a group) after its state word, into the caller's e_name,
# e_claude (empty when there is none), e_layout (empty when there is none) and
# e_cwd (~ expanded, trailing slashes dropped; a relative path is left as
# written, the caller says what it is relative to). Says what is wrong with the
# line and returns 1 when it is malformed. The name obeys the character rule of
# _rcw_checkname, the parenthesised Claude name too, the layout name the rule of
# _rcw_checklayout, and, parentheses and brackets being illegal in names, none
# of them can be confused.
_rcw_split_entry() {
  local rest=$1 name cwd cname= lname=
  name=${rest%% = *}
  name=${name%%[[:space:]]#}
  if [[ $name =~ '^(.*[^[:space:]])[[:space:]]*\[([^][]*)\]$' ]]; then
    name=$match[1] lname=$match[2]
    _rcw_checklayout "$lname" 2>/dev/null || {
      print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$2: ignoring '$3' (bad layout name '$lname': letters, digits . _ - only)"
      return 1
    }
  fi
  if [[ $name == *[\(\)]* ]]; then
    if [[ $name =~ '^([^()]*[^()[:space:]])[[:space:]]*\(([^()]*)\)$' ]]; then
      name=$match[1] cname=$match[2]
    else
      print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$2: ignoring '$3' (expected <name>, <name> (<claude name>) or <name> (<claude name>) [<layout>] before ' = ')"
      return 1
    fi
  fi
  cwd=${rest#* = }
  cwd=${${cwd##[[:space:]]#}%%[[:space:]]#}
  if [[ -z $cwd ]] || ! _rcw_checkname "$name" 2>/dev/null || { [[ -n $cname ]] && ! _rcw_checkname "$cname" 2>/dev/null }; then
    print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$2: ignoring '$3' (bad name, bad claude name or empty cwd)"
    return 1
  fi
  cwd=$(_rcw_untilde "$cwd")
  [[ $cwd == /?*/ ]] && cwd=${cwd%%/#}
  e_name=$name e_claude=$cname e_layout=$lname e_cwd=$cwd
}

# _rcw_split_head <text> <line number> <whole line>: split the part of a group
# header after its state word and before its colon, "<name> [<layout>] [= <root>]",
# into the caller's e_name, e_layout and e_root (~ expanded, empty when the
# header has no root). Returns 1, saying why, when it is malformed.
_rcw_split_head() {
  local rest=$1 name root= lname=
  name=${rest%% = *}
  name=${name%%[[:space:]]#}
  if [[ $rest == *' = '* ]]; then
    root=${rest#* = }
    root=${${root##[[:space:]]#}%%[[:space:]]#}
    if [[ -z $root ]]; then
      print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$2: ignoring '$3' (empty root)"; return 1
    fi
    root=$(_rcw_untilde "$root")
    if [[ $root != /* ]]; then
      print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$2: ignoring '$3' (the root must be a full path, or start with ~)"; return 1
    fi
    [[ $root == /?*/ ]] && root=${root%%/#}
  fi
  if [[ $name =~ '^(.*[^[:space:]])[[:space:]]*\[([^][]*)\]$' ]]; then
    name=$match[1] lname=$match[2]
    _rcw_checklayout "$lname" 2>/dev/null || {
      print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$2: ignoring '$3' (bad layout name '$lname': letters, digits . _ - only)"
      return 1
    }
  fi
  if ! _rcw_checkname "$name" 2>/dev/null; then
    print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$2: ignoring '$3' (bad project name)"; return 1
  fi
  e_name=$name e_layout=$lname e_root=$root
}

# _rcw_abs_in <root> <path>: the absolute form of a tab's path in a group that
# has a root: `.` is the root, a relative path is under it, anything else (full
# or ~ expanded already) is itself.
_rcw_abs_in() {
  local r
  if [[ $2 == /* ]]; then
    r=$2
  elif [[ $2 == . ]]; then
    r=$1
  else
    r=${1%/}/$2
    r=${r:a}
  fi
  [[ $r == /?*/ ]] && r=${r%%/#}
  print -r -- $r
}

# _rcw_rel_in <root> <abs path>: how to write an absolute path in a group that
# has a root: `.`, a path relative to it when it lies under it, else the path in
# its usual form (~ for $HOME).
_rcw_rel_in() {
  if [[ -n $1 && $2 == $1 ]]; then
    print -r -- .
  elif [[ -n $1 && $2 == ${1%/}/?* ]]; then
    print -r -- ${2#${1%/}/}
  else
    _rcw_tilde "$2"
  fi
}

# _rcw_pair_at <cwd> <claude name>: print the key (see _rcw_load_projects) of the
# tab that already runs that Claude conversation name in that directory, or
# nothing. Two panes on one conversation would fight over it, so no pair may
# appear twice in the file. Reads the caller's tabcwd and tabclaude.
_rcw_pair_at() {
  local k
  for k in ${(k)tabcwd}; do
    [[ $tabcwd[$k] == $1 && $tabclaude[$k] == $2 ]] && { print -r -- $k; return 0 }
  done
  return 1
}

# _rcw_load_projects: read the projects file into the caller's locals (visible here
# through zsh's dynamic scoping):
#   defined     project names in file order
#   infile      name -> on|off
#   multi       name -> 1 for a project written as a group of tabs
#   ntabs       name -> how many tabs it has (1 for a single-line project)
#   projroot    name -> the group's root directory (~ expanded), only for a
#               group whose header has one: `on Acme = ~/code/acme:`
#   projlayout  name -> the layout named on the project's own line or header,
#               when there is one: `on Acme [main-shell]:`, `on notes
#               [main-shell] = ~/notes`
# and, per tab, keyed "<project>:<n>" (n counts from 1 in file order; a
# project name holds no colon):
#   tabstate    on|off: whether the tab is open when its project is. A tab line
#               of a group may start with a state word (`on  App = <cwd>`,
#               `off Tutorials = <cwd>`); without one it is on, so files written
#               before tabs had a state keep working. A single-line project's
#               one tab is always on. The tab names `on` and `off` are refused.
#   tabname     the tab's name (for a single-line project, its Claude name)
#   tablabel    what its window is labelled: the tab name in a group, else the
#               Claude name
#   tabcwd      its cwd, absolute (~ expanded; in a group with a root, `.` is
#               the root and a relative path is under it)
#   tabpath     its path as written in the file (~ expanded), for rewrites
#   tabclaude   what its Claude conversations, panes are named after: the
#               parenthesised name, else the project name (single-line) or
#               "<project> <tab>" (group)
#   tablayout   the layout named on the tab's own line, when there is one (a
#               single-line project's is the project's); _rcw_layout_of says
#               which layout a tab gets in the end
#   tabline     its line number in the file, for messages
# A project is a line `on|off <name> [(<claude name>)] [<layout>] = <cwd>` (one
# tab), or a header `on|off <name> [<layout>] [= <root>]:` followed by indented
# lines `[on|off] <tab> [(<claude name>)] [<layout>] = <path>`, one tab each, in
# order. Comments and blank lines may sit anywhere,
# between a group's lines too, and do not end the group; the next line that
# starts in column 0 does. A column-0 line that is neither is reported and
# skipped, as before (it stays in the file untouched: every rewrite goes through
# awk line by line). Problems in a group (an indented line outside any group, a
# bad or repeated tab name, a header without tabs, a relative path in a group
# without a root), a single-line project whose folder is not a full path (or
# ~, ~/...), and a (cwd, Claude name) pair
# that appears twice anywhere are errors: all are reported, naming the lines,
# and the load fails (returns 1) so nothing acts on a file that means two
# things. A file with Windows (CRLF) line endings is refused outright, saying
# how to convert it: the rewrites would not recognise its lines.
_rcw_load_projects() {
  defined=() infile=() multi=() ntabs=() tabname=() tablabel=() tabcwd=() tabclaude=() tabline=() tabstate=()
  projroot=() projlayout=() tablayout=() tabpath=()
  [[ -r $RCW_PROJECTS_FILE ]] || { print -ru2 "$_rcw_prog: cannot read projects file: $RCW_PROJECTS_FILE"; return 1 }
  if [[ $(<$RCW_PROJECTS_FILE) == *$'\r'* ]]; then
    print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE has Windows (CRLF) line endings, which the tools cannot rewrite; convert it with: perl -pi -e 's/\\r\$//' '$RCW_PROJECTS_FILE'"
    return 1
  fi
  local line rest state grp= k other claude tstate path
  local -i n=0 bad=0 skipping=0 i grpline=0
  local e_name e_claude e_cwd e_layout e_root
  while IFS= read -r line || [[ -n $line ]]; do
    (( ++n ))
    [[ -z ${line//[[:space:]]/} || $line == [[:space:]]#'#'* ]] && continue

    if [[ $line == [[:space:]]* ]]; then
      # a tab of the group above
      if [[ -z $grp ]]; then
        (( skipping )) || { print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: '${line##[[:space:]]#}' is indented but follows no 'on|off <name>:' header"; bad=1 }
        continue
      fi
      rest=${line##[[:space:]]#}
      if [[ $rest != *' = '* ]]; then
        print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: '$rest' in group $grp is not '<tab> [(<claude name>)] [<layout>] = <path>'"; bad=1; continue
      fi
      # an optional leading state word (a tab named "on call" would read as the
      # tab "call", on: tab names do not start with a word `on` or `off`)
      tstate=on
      if [[ $rest =~ '^(on|off)[[:space:]]+(.+)$' && $match[2] == *' = '* ]]; then
        tstate=$match[1] rest=$match[2]
      fi
      _rcw_split_entry "$rest" $n "$line" || { bad=1; continue }
      if [[ $e_name == (on|off) ]]; then
        print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: '$e_name' cannot be a tab name in $grp (on and off are a tab's state words)"; bad=1; continue
      fi
      path=$e_cwd
      if [[ $e_cwd != /* ]]; then
        if [[ -n $projroot[$grp] ]]; then
          e_cwd=$(_rcw_abs_in "$projroot[$grp]" "$e_cwd")
        else
          print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: '$path' is a relative path, but $grp has no root (give the header one, 'on|off $grp = <dir>:', or write a full path)"; bad=1; continue
        fi
      fi
      i=$ntabs[$grp]
      for (( k = 1; k <= i; k++ )); do
        if [[ ${(L)tabname[${grp}:${k}]} == ${(L)e_name} ]]; then
          print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: tab '$e_name' of $grp is already defined at line $tabline[${grp}:${k}]"; bad=1; continue 2
        fi
      done
      claude=${e_claude:-$grp $e_name}
      other=$(_rcw_pair_at "$e_cwd" "$claude") &&
        { print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: tab '$e_name' of $grp and line $tabline[$other] both run Claude name '$claude' in $e_cwd"; bad=1; continue }
      (( ++ntabs[$grp] ))
      k=${grp}:${ntabs[$grp]}
      tabname[$k]=$e_name tablabel[$k]=$e_name tabcwd[$k]=$e_cwd tabpath[$k]=$path tabclaude[$k]=$claude tabline[$k]=$n tabstate[$k]=$tstate tablayout[$k]=$e_layout
      continue
    fi

    # a column-0 line ends the group above, which must have had a tab
    if [[ -n $grp && $ntabs[$grp] == 0 ]]; then
      print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$grpline: $grp has no tabs (indent '<tab> = <path>' lines under it, or remove it)"; bad=1
    fi
    grp= skipping=0

    if [[ $line =~ '^(on|off)[[:space:]]+(.+)$' && $match[2] == *:[[:space:]]# ]]; then
      # a group's header, with or without a root
      state=$match[1] rest=$match[2]
      rest=${rest%%[[:space:]]#:[[:space:]]#}
      _rcw_split_head "$rest" $n "$line" || { bad=1; skipping=1; continue }
      if [[ -n $infile[$e_name] ]]; then
        print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: ignoring a second '$e_name'"; skipping=1; continue
      fi
      defined+=($e_name)
      infile[$e_name]=$state multi[$e_name]=1 ntabs[$e_name]=0
      [[ -n $e_root ]] && projroot[$e_name]=$e_root
      [[ -n $e_layout ]] && projlayout[$e_name]=$e_layout
      grp=$e_name grpline=$n
    elif [[ $line =~ '^(on|off)[[:space:]]+(.+)$' && $match[2] == *' = '* ]]; then
      state=$match[1] rest=$match[2]
      _rcw_split_entry "$rest" $n "$line" || continue
      if [[ -n $infile[$e_name] ]]; then
        print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: ignoring a second '$e_name'"
        continue
      fi
      # the same rule as a group's root: a relative folder would be a different
      # one in every directory a command runs in
      if [[ $e_cwd != /* ]]; then
        print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: the folder of $e_name, '$e_cwd', must be a full path, or start with ~/ (or be ~)"; bad=1; continue
      fi
      claude=${e_claude:-$e_name}
      other=$(_rcw_pair_at "$e_cwd" "$claude") &&
        { print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: '$e_name' and line $tabline[$other] both run Claude name '$claude' in $e_cwd"; bad=1; continue }
      defined+=($e_name)
      infile[$e_name]=$state ntabs[$e_name]=1
      [[ -n $e_layout ]] && projlayout[$e_name]=$e_layout
      k=${e_name}:1
      tabname[$k]=$claude tablabel[$k]=$claude tabcwd[$k]=$e_cwd tabpath[$k]=$e_cwd tabclaude[$k]=$claude tabline[$k]=$n tabstate[$k]=on tablayout[$k]=$e_layout
    else
      print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$n: ignoring '$line' (expected: on|off <name> = <cwd>, or on|off <name>: with indented tabs)"
    fi
  done < $RCW_PROJECTS_FILE
  if [[ -n $grp && $ntabs[$grp] == 0 ]]; then
    print -ru2 "$_rcw_prog: $RCW_PROJECTS_FILE:$grpline: $grp has no tabs (indent '<tab> = <path>' lines under it, or remove it)"; bad=1
  fi
  (( ! bad ))
}

# _rcw_on_tabs <project>: print the numbers (file order) of the project's tabs
# that are on, space-separated. A tab with no state recorded counts as on.
# Reads the caller's ntabs and tabstate.
_rcw_on_tabs() {
  local -a ons
  local -i i
  for (( i = 1; i <= $ntabs[$1]; i++ )); do
    [[ $tabstate[${1}:${i}] == off ]] || ons+=($i)
  done
  print -r -- "$ons"
}

# _rcw_check_on_tab <project>: fail, saying how to fix it, when none of the
# project's tabs is on (only a hand-edited file gets there: the tools never turn
# the last one off). Opening such a project would build nothing.
_rcw_check_on_tab() {
  local -a ons
  ons=($(_rcw_on_tabs "$1"))
  (( $#ons )) && return 0
  print -ru2 "$_rcw_prog: no tab of $1 is on, so there is nothing to open; mark one on in $RCW_PROJECTS_FILE (put 'on' in front of a tab line under '$1:') or run: rtab -p '$1' $tabname[${1}:1]"
  return 1
}

# _rcw_missing_cwd <project>: print the first of the project's open (on) tabs'
# cwds that is not a directory (and fail); print nothing and succeed when all
# are. Reads the caller's ntabs, tabstate and tabcwd.
_rcw_missing_cwd() {
  local -i i
  for i in $(_rcw_on_tabs "$1"); do
    [[ -d $tabcwd[${1}:${i}] ]] || { print -r -- $tabcwd[${1}:${i}]; return 1 }
  done
}

# _rcw_tabs_word <n>: "1 tab", "14 tabs".
_rcw_tabs_word() {
  (( $1 == 1 )) && print -r -- "1 tab" || print -r -- "$1 tabs"
}

# _rcw_tabs_phrase <project> <how many are on>: "14 tabs", or "2 of 3 tabs" when
# some are off.
_rcw_tabs_phrase() {
  if (( $2 == $ntabs[$1] )); then
    _rcw_tabs_word $2
  else
    print -r -- "$2 of $(_rcw_tabs_word $ntabs[$1])"
  fi
}

# _rcw_opened_msg <project>: "opened <project>", with the tab count in
# parentheses for a project of several tabs ("(14 tabs)", "(2 of 3 tabs)" when
# some are off; the verdict line of rproj and rstart; the Lua actions read the
# project name off it).
_rcw_opened_msg() {
  local -a ons
  ons=($(_rcw_on_tabs "$1"))
  print -r -- "opened $1${multi[$1]:+ ($(_rcw_tabs_phrase "$1" $#ons))}"
}

# _rcw_scan_sessions: (re)fill, in the caller's locals (zsh's dynamic scoping),
#   open_id     project name -> full ID of the Rex session labelled with it
#   open_dup    project name -> how many sessions carry that label, only when
#               more than one (a label can be ambiguous in Rex, which is why
#               everything after this speaks in full IDs and passes -s)
#   open_order  the open projects' names in the order Rex lists their sessions
# Only labels that are projects in the file (the caller's `defined`) are
# recorded: every other session is not ours and is never looked at again. Call
# it again whenever the answer may have changed; a batch does so between
# projects. A label is compared as text, never as a pattern (a session of yours
# labelled `zz*` is not the project zzAcme). Returns 1, saying so, when Rex does
# not answer with a session list: going on as if nothing were open would open
# duplicates.
_rcw_scan_sessions() {
  open_id=() open_dup=() open_order=()
  local tsv id name
  _rcw_rex_json "the session list" ls --json || return 1
  tsv=$(jq -r 'if type == "object" and ((.sessions // []) | type) == "array"
               then (.sessions // [])[]
                    | if (.session_id | type) == "string" then [.session_id, (.label // "" | tostring)] | @tsv
                      else error("a session without an id") end
               else error("no sessions array") end' <<<$REPLY 2>/dev/null) ||
    { print -ru2 "$_rcw_prog: could not read the session list from rex: \`rex ls --json\` did not print the JSON expected"; return 1 }
  while IFS=$'\t' read -r id name; do
    [[ -n $id ]] || continue
    (( ${defined[(Ie)$name]} )) || continue
    if [[ -n $open_id[$name] ]]; then
      open_dup[$name]=$(( ${open_dup[$name]:-1} + 1 ))
    else
      open_id[$name]=$id
      open_order+=($name)
    fi
  done <<<$tsv
}

# _rcw_rex_json <what> <rex args...>: run a `rex ... --json` command that reads
# something, and set REPLY to what it printed, which must be a JSON object. Rex's
# stderr is kept out of it (a warning there would make the JSON unreadable) and
# goes into the message when the command fails: "could not read <what> from
# rex: ...", returning 1. Never guess an answer from a failed read.
_rcw_rex_json() {
  local what=$1 errf err
  shift
  REPLY=
  errf=$(mktemp "${TMPDIR:-/tmp}/rcw.XXXXXX") || return 1
  if ! REPLY=$(rex "$@" 2>$errf); then
    err=$(<$errf); rm -f $errf
    print -ru2 "$_rcw_prog: could not read $what from rex: ${${err//$'\n'/ }:-rex $* failed}"
    return 1
  fi
  rm -f $errf
  if ! jq -e 'type == "object"' <<<$REPLY >/dev/null 2>&1; then
    print -ru2 "$_rcw_prog: could not read $what from rex: \`rex $*\` did not print the JSON expected"
    return 1
  fi
}

# _rcw_caller: print the IDs of the session and window this shell sits in
# ("<session id> <window id>"), or nothing from a terminal outside Rex. whoami
# reads $REX_BLOCK.
_rcw_caller() {
  rex whoami --json 2>/dev/null | jq -r 'select(.session_id) | "\(.session_id) \(.window_id // "")"' 2>/dev/null
}

# _rcw_template_window <session id> <tab key>: print the ID of the window of
# that tab in that session. The tool owns the windows that carry its tabs'
# labels (tablabel); any other window in the session is the user's and is never
# looked at. For a single-line project the label is the project's Claude name;
# failing that, the window labelled with the project's name, which is what it
# was called before windows took the Claude name and what a window opened
# before its Claude name was changed in the projects file may still be called. A
# tab of a group has no such fallback: its label is its name. Prints nothing
# when there is none; the first one when there are two. Fails, saying so, when
# the session cannot be read (an unread session is not one without the window).
_rcw_template_window() {
  local k=$2 old=${2%:*}
  [[ -n $multi[$old] ]] && old=$tablabel[$k]
  _rcw_rex_json "the windows of session $1" session inspect $1 --json || return 1
  jq -r --arg l "$tablabel[$k]" --arg p "$old" \
    '([.windows[]? | select(.label == $l) | .window_id] + [.windows[]? | select(.label == $p) | .window_id])[0] // empty' <<<$REPLY 2>/dev/null
}

# --- layouts ----------------------------------------------------------------
#
# A layout is a pane template, a file `<name>.layout` of lines `role kind
# [direction anchor ratio]` (see share/layouts/watch-main-scratch-shell.layout).
# The shipped ones are in share/layouts/, your own in <configdir>/layouts/; a
# file of yours with the name of a shipped one wins. A layout's description is
# the first comment line of its file. Which layout a tab gets: its own `[name]`
# in the projects file, else its project's, else the default (RCW_LAYOUT).

# _rcw_default_layout: print the name of the default layout.
_rcw_default_layout() {
  print -r -- ${RCW_LAYOUT:-main-shell}
}

# _rcw_layouts_scan: fill the globals _rcw_lay_names (default first, then the
# others by name), _rcw_lay_path and _rcw_lay_desc (name -> file, first comment
# line) from the config dir's layouts/ and the repo's share/layouts/. A file whose name is not a layout name is skipped.
typeset -ga _rcw_lay_names
typeset -gA _rcw_lay_path _rcw_lay_desc
_rcw_layouts_scan() {
  local d f n line def
  _rcw_lay_names=() _rcw_lay_path=() _rcw_lay_desc=()
  def=$(_rcw_default_layout)
  for d in $_rcw_cfg/layouts $_rcw_root/share/layouts; do
    for f in $d/*.layout(N.); do
      n=${${f:t}%.layout}
      _rcw_checklayout "$n" 2>/dev/null || continue
      [[ -n $_rcw_lay_path[$n] ]] || _rcw_lay_path[$n]=$f
    done
  done
  for n in ${(k)_rcw_lay_path}; do
    _rcw_lay_desc[$n]=
    while IFS= read -r line; do
      line=${line%$'\r'}
      [[ $line == [[:space:]]#'#'* ]] || continue
      line=${line##[[:space:]]#'#'[[:space:]]#}
      _rcw_lay_desc[$n]=$line
      break
    done < $_rcw_lay_path[$n] 2>/dev/null
  done
  [[ -n $_rcw_lay_path[$def] ]] && _rcw_lay_names+=($def)
  _rcw_lay_names+=(${(o)${(k)_rcw_lay_path}:#$def})
}

# _rcw_layout_of <tab key>: set REPLY to the name of the layout the tab gets:
# its own, else its project's, else the default. Reads the caller's tablayout
# and projlayout.
_rcw_layout_of() {
  REPLY=${tablayout[$1]:-${projlayout[${1%:*}]:-$(_rcw_default_layout)}}
}

# _rcw_layouts_say: the available layouts on one line, for messages.
_rcw_layouts_say() {
  local n def
  local -a out
  [[ -n $_rcw_lay_names ]] || _rcw_layouts_scan
  def=$(_rcw_default_layout)
  for n in $_rcw_lay_names; do
    [[ $n == $def ]] && out+=("$n (default)") || out+=($n)
  done
  print -r -- ${(j:, :)out}
}

# typeset -gA: the layouts read so far, name -> its panes, one per line, as
# "role kind direction anchor ratio" (- for the empty ones of the first pane)
typeset -gA _rcw_tplc

# _rcw_template_parse <file>: parse and validate a layout file into the caller's
# parallel arrays t_role t_kind t_dir t_anchor t_ratio (one element per pane, in
# file order; the first pane's dir/anchor/ratio are empty). Everything is checked
# before anything is created, so a typo cannot leave half a project behind. A
# line's trailing carriage return (a file saved with Windows line endings) is
# dropped.
_rcw_template_parse() {
  t_role=() t_kind=() t_dir=() t_anchor=() t_ratio=()
  [[ -r $1 ]] || { print -ru2 "$_rcw_prog: cannot read layout file: $1"; return 1 }
  local line
  local -a f
  local -i n=0
  while IFS= read -r line || [[ -n $line ]]; do
    (( ++n ))
    line=${line%$'\r'}   # a file saved with Windows (CRLF) line endings
    [[ -z ${line//[[:space:]]/} || $line == [[:space:]]#'#'* ]] && continue
    f=(${=line})
    local where="$1:$n"
    if [[ $f[1] != [A-Za-z0-9]* || $f[1] == *[^A-Za-z0-9._-]* ]]; then
      print -ru2 "$_rcw_prog: $where: role '$f[1]' must start alphanumeric and use only letters, digits . _ -"; return 1
    fi
    if (( ${t_role[(Ie)$f[1]]} )); then
      print -ru2 "$_rcw_prog: $where: duplicate role '$f[1]'"; return 1
    fi
    case $f[2] in
      claude|shell) ;;
      *) print -ru2 "$_rcw_prog: $where: unknown kind '$f[2]' (claude or shell)"; return 1 ;;
    esac
    if (( $#t_role == 0 )); then
      (( $#f == 2 )) || { print -ru2 "$_rcw_prog: $where: the first pane takes no placement"; return 1 }
      t_dir+=('') t_anchor+=('') t_ratio+=('')
    else
      (( $#f == 5 )) || { print -ru2 "$_rcw_prog: $where: expected '<role> <kind> <direction> <anchor> <ratio>'"; return 1 }
      case $f[3] in
        right|left|above|below) ;;
        *) print -ru2 "$_rcw_prog: $where: unknown direction '$f[3]' (right, left, above or below)"; return 1 ;;
      esac
      (( ${t_role[(Ie)$f[4]]} )) || { print -ru2 "$_rcw_prog: $where: anchor '$f[4]' is not a role defined on an earlier line"; return 1 }
      [[ $f[5] == <1-99> ]] || { print -ru2 "$_rcw_prog: $where: ratio '$f[5]' must be a whole number from 1 to 99"; return 1 }
      t_dir+=($f[3]) t_anchor+=($f[4]) t_ratio+=($f[5])
    fi
    t_role+=($f[1]) t_kind+=($f[2])
  done < $1
  (( $#t_role )) || { print -ru2 "$_rcw_prog: no panes in layout: $1"; return 1 }
}

# _rcw_tpl_load <layout name> [<who>]: read a layout into _rcw_tplc (once).
# Says, and fails, when there is no such layout (listing the ones there are;
# <who> is what asked for it, for the message) or the file is invalid.
_rcw_tpl_load() {
  [[ -n $_rcw_tplc[$1] ]] && return 0
  local -a t_role t_kind t_dir t_anchor t_ratio lines
  local -i i
  [[ -n $_rcw_lay_names ]] || _rcw_layouts_scan
  if [[ -z $_rcw_lay_path[$1] ]]; then
    print -ru2 "$_rcw_prog: no layout '$1'${2:+ (used by $2)}; the layouts are: $(_rcw_layouts_say) (rproj --layouts lists them, ${_rcw_cfg/#$HOME/~}/layouts/ is where yours go)"
    return 1
  fi
  _rcw_template_parse $_rcw_lay_path[$1] || return 1
  for (( i = 1; i <= $#t_role; i++ )); do
    lines+=("$t_role[$i] $t_kind[$i] ${t_dir[$i]:--} ${t_anchor[$i]:--} ${t_ratio[$i]:--}")
  done
  _rcw_tplc[$1]=${(F)lines}
}

# _rcw_templates_check <tab key>...: read the layouts of those tabs (see
# _rcw_layout_of), failing before anything is built when one is missing or
# invalid. Run it in the shell that builds, not in a $( ), so what it read stays
# read.
_rcw_templates_check() {
  local k
  local -i bad=0
  for k in "$@"; do
    _rcw_layout_of $k
    _rcw_tpl_load $REPLY "${k%:*}${multi[${k%:*}]:+ $tabname[$k]}" || bad=1
  done
  (( ! bad ))
}

# _rcw_check_project_layouts <project>: _rcw_templates_check of the tabs of the
# project that are on.
_rcw_check_project_layouts() {
  local -a keys
  local i
  for i in $(_rcw_on_tabs "$1"); do keys+=("${1}:${i}"); done
  _rcw_templates_check $keys
}

# _rcw_tpl_set <tab key>: set the caller's t_role t_kind t_dir t_anchor t_ratio
# to the panes of the tab's layout.
_rcw_tpl_set() {
  local name line
  local -a f
  _rcw_layout_of $1
  name=$REPLY
  _rcw_tpl_load $name "${1%:*}${multi[${1%:*}]:+ $tabname[$1]}" || return 1
  t_role=() t_kind=() t_dir=() t_anchor=() t_ratio=()
  for line in "${(@f)_rcw_tplc[$name]}"; do
    f=(${=line})
    t_role+=($f[1]) t_kind+=($f[2]) t_dir+=("${f[3]/#-/}") t_anchor+=("${f[4]/#-/}") t_ratio+=("${f[5]/#-/}")
  done
}

# _rcw_pane_cmd <tab key> <i>: set the caller's `cmdv` to the words that go
# after Rex's own options for template pane <i>: nothing for a shell pane (Rex
# runs the shell), else `-- /bin/zsh -lc '<script>' rcw <helper> '<ClaudeName>
# <Role>' args...`. The conversation is named after the tab's Claude name (the
# caller's tabclaude), and _rcw_fill gives the pane that same name as its label.
# The script is a constant; the helper, the session name and the args reach it
# as positional parameters, never interpolated into it, so no name can break the
# quoting. It runs the helper and then, in place of the pane closing when claude
# exits, execs an interactive login shell, so the pane stays usable (and exiting
# that shell closes the pane). -l: a login zsh reads ~/.zprofile, where claude
# has to be on PATH; Rex's own shell wrapper is not interactive, so no ~/.zshrc.
_rcw_pane_cmd() {
  cmdv=()
  local -a t_role t_kind t_dir t_anchor t_ratio
  _rcw_tpl_set "$1" || return 1
  [[ $t_kind[$2] == claude ]] || return 0
  # the role's own args (RCW_ROLE_ARGS: role, args, role, args...), split on
  # whitespace, go after the ones every claude pane gets
  local r a
  local -a rolev
  for r a in "${RCW_ROLE_ARGS[@]}"; do
    [[ $r == $t_role[$2] ]] && rolev+=(${=a})
  done
  cmdv=(-- /bin/zsh -lc '"$@"; exec "${SHELL:-/bin/zsh}" -il' rcw "$RCW_HELPER" "$tabclaude[$1] $t_role[$2]" "${RCW_CLAUDE_ARGS[@]}" $rolev)
}

# _rcw_fill <tab key> <session id> <first block>: given the tab's first pane
# (already created, with its command), label it and carve out the rest of the
# template, every pane starting in the tab's cwd. A pane is labelled "<Claude
# name> <Role>", the name of the conversation a claude pane runs (the shell pane
# follows suit), so what Rex shows on a pane is what Claude calls it. Each new
# pane splits the block of its anchor role; its ratio is the percentage the NEW
# pane gets. The panes are those of the tab's layout (_rcw_layout_of).
_rcw_fill() {
  local tab=$1 sid=$2 cwd=$tabcwd[$1] out stem=$tabclaude[$1]
  local -A blk
  local -a cmdv t_role t_kind t_dir t_anchor t_ratio
  local -i i
  _rcw_tpl_set "$tab" || return 1
  blk[$t_role[1]]=$3
  rex block rename "$3" "$stem $t_role[1]" -s $sid >/dev/null || return 1
  for (( i = 2; i <= $#t_role; i++ )); do
    _rcw_pane_cmd "$tab" $i
    out=$(rex split -b $blk[$t_anchor[$i]] -s $sid --split=$t_dir[$i] --ratio $t_ratio[$i] \
      --label "$stem $t_role[$i]" --focus=false -c "$cwd" --json $cmdv) || return 1
    blk[$t_role[$i]]=$(jq -er '.block_ids[0]' <<<$out) || return 1
  done
}

# _rcw_make_window <tab key> <session id>: add the tab's window to an existing
# session as its new last window, without focusing it, with its first pane
# running (labelled with the tab's tablabel), and print "<window id> <first
# block id>". The rest of the panes are _rcw_fill's.
_rcw_make_window() {
  local out
  local -a cmdv
  _rcw_pane_cmd "$1" 1
  out=$(rex window new "$tablabel[$1]" -s $2 -c "$tabcwd[$1]" --focus=false --json $cmdv) || return 1
  print -r -- "$(jq -er '.window_id' <<<$out) $(jq -er '.block_ids[0]' <<<$out)"
}

# _rcw_fill_windows <session id> <tab key> <first block> [<tab key> <first
# block>...]: _rcw_fill several windows at once. Splitting inside one window
# has to go in order (each split anchors on an earlier pane), but the windows
# do not depend on each other, so each runs as its own background job: the
# time to open a project is that of one tab plus Rex's per-call overhead, not
# of fourteen in a row. At most ${RCW_JOBS:-16} at a time. Returns 1 if any
# failed (the rest still finish), and leaves the tab keys of the ones that
# failed in fill_failed (the caller's, if it declares one), so a caller can
# keep the windows that were filled and close only the half-built ones.
_rcw_fill_windows() {
  local sid=$1
  local -a pids keys
  local -i bad=0 max=${RCW_JOBS:-16} j
  fill_failed=()
  shift
  while (( $# >= 2 )); do
    if (( $#pids >= max )); then
      wait $pids[1] || { bad=1; fill_failed+=("$keys[1]") }
      pids[1]=() keys[1]=()
    fi
    ( _rcw_fill "$1" $sid "$2" ) &
    pids+=($!) keys+=("$1")
    shift 2
  done
  for (( j = 1; j <= $#pids; j++ )); do
    wait $pids[$j] || { bad=1; fill_failed+=("$keys[$j]") }
  done
  return $bad
}

# _rcw_new_window <tab key> <session id>: make a tab's window (see
# _rcw_make_window) and fill it; print its window ID (rproj -r and -a use this).
# A failure part-way closes what was made, so no half-built window is left
# behind.
_rcw_new_window() {
  local made wid
  made=$(_rcw_make_window "$1" $2) || return 1
  wid=${made%% *}
  if ! _rcw_fill "$1" $2 "${made#* }"; then
    rex window close $wid -s $2 >/dev/null 2>&1
    return 1
  fi
  print -r -- $wid
}

# _rcw_open <project>: open a project — create a session labelled <project>
# whose windows, one per tab that is on, in file order, are built from the template, every
# pane starting in its tab's cwd — and print the session's full ID. Tabs that
# are off are not built (a project with none on is refused). The first on
# tab's window comes with the session (`rex new`, the session's cwd is that
# tab's), the others are added as windows; the windows are created one after
# the other, so their order is the file's, and then filled concurrently (see
# _rcw_fill_windows). Refuses when a session with that label already exists, or
# when any on tab's cwd is missing (before creating anything). A failure
# part-way kills the new session (by ID), so nothing half-built remains.
# Afterwards the session is moved before the first open project that follows it
# in the file, so open sessions stay in file order; a session that is not a
# project in the file is never moved. Reads the caller's `defined`, the tab
# arrays, and open_id/open_dup/open_order as of the caller's last
# _rcw_scan_sessions; it rescans before creating anything, so a stale scan
# cannot cause a duplicate.
_rcw_open() {
  local want=$1 out sid t miss made
  local -a cmdv fill ons
  local -i i
  _rcw_check_on_tab "$want" || return 1
  ons=($(_rcw_on_tabs "$want"))
  _rcw_check_project_layouts "$want" || return 1
  miss=$(_rcw_missing_cwd "$want") || { print -ru2 "$_rcw_prog: the cwd of $want does not exist: $miss"; return 1 }
  _rcw_scan_sessions || return 1
  if [[ -n $open_id[$want] ]]; then
    print -ru2 "$_rcw_prog: a Rex session labelled $want already exists; not opening a second"
    return 1
  fi
  _rcw_pane_cmd "${want}:$ons[1]" 1
  out=$(rex new "$want" --cwd "$tabcwd[${want}:$ons[1]]" --window "$tablabel[${want}:$ons[1]]" --json $cmdv) || { print -ru2 "$_rcw_prog: could not create session $want"; return 1 }
  sid=$(jq -er '.session_id' <<<$out) || return 1
  fill=("${want}:$ons[1]" "$(jq -er '.initial_windows[0].block_ids[0]' <<<$out)")
  for i in $ons[2,-1]; do
    if ! made=$(_rcw_make_window "${want}:${i}" $sid); then
      rex kill $sid >/dev/null 2>&1
      print -ru2 "$_rcw_prog: could not build $want (tab $tabname[${want}:${i}])"
      return 1
    fi
    fill+=("${want}:${i}" "${made#* }")
  done
  if ! _rcw_fill_windows $sid $fill; then
    rex kill $sid >/dev/null 2>&1
    print -ru2 "$_rcw_prog: could not build $want"
    return 1
  fi
  # the new session is last; the open project sessions are in open_order (from
  # the rescan above, so without the new one): go before the first that follows
  # $want in the file, else it is already where it belongs
  local -i li=${defined[(ie)$want]}
  for t in $open_order; do
    if (( ${defined[(ie)$t]} > li )); then
      rex session move $sid --before $open_id[$t] >/dev/null 2>&1 ||
        print -ru2 "$_rcw_prog: could not move $want to its place in the session order (left last)"
      break
    fi
  done
  print -r -- $sid
}

# _rcw_show <session id> <project>: select the session in the Rex app, best
# effort. It is a client action, which the app only performs with Remote Control
# switched on (Settings > General, off by default); a refusal is not an error,
# only a hint.
_rcw_show() {
  local err
  if err=$(rex do session.select session_id=$1 2>&1); then
    print -r -- "$_rcw_prog: showing $2 in the Rex app"
  else
    err=${err%%$'\n'*}
    print -r -- "$_rcw_prog: could not show it in the app (${err#Error: }); pick $2 in the app's sidebar (View > Toolbar Layout > Left or Right) or switch with session.next/session.previous"
  fi
}

# --- the projects file's tab marks, and writing the file ---------------------
#
# Every rewrite of the projects file goes through _rcw_rewrite, by awk, line by
# line, so every line the edit does not concern stays exactly as written. It
# takes a lock (a directory next to the file, so two tools writing at once
# cannot lose each other's change: the awk reads the file again under the lock),
# writes the result to a temporary file in the same directory, made as a copy of
# the file so it has its mode, and renames it over the real file (the one a
# symlink points at, so a dotfiles link stays a link): the file is replaced in
# one step, never half-written. Nothing is replaced when the result is
# identical to the file.

# _rcw_lock / _rcw_unlock: take and release the write lock of the projects file,
# a directory called <file>.lock. A lock older than a minute is a crashed
# tool's and is broken. Two waiters can both see the same stale lock, and the
# second must not remove the fresh lock the first took after breaking it, so
# breaking takes a lock of its own, <file>.lock.break, and looks at the lock's
# age again under it: only a lock still stale then is removed. (A break lock
# older than a minute is a breaker that crashed in that instant, and is removed
# in turn.) _rcw_lock fails (saying so) after 10 seconds.
_rcw_lock() {
  local lock=${RCW_PROJECTS_FILE:A}.lock
  local -i i
  for (( i = 0; i < 100; i++ )); do
    mkdir $lock 2>/dev/null && return 0
    if [[ -n $(find $lock -maxdepth 0 -mmin +1 2>/dev/null) ]]; then
      if mkdir $lock.break 2>/dev/null; then
        [[ -n $(find $lock -maxdepth 0 -mmin +1 2>/dev/null) ]] && rmdir $lock 2>/dev/null
        rmdir $lock.break 2>/dev/null
        continue
      fi
      [[ -n $(find $lock.break -maxdepth 0 -mmin +1 2>/dev/null) ]] && rmdir $lock.break 2>/dev/null
    fi
    sleep 0.1
  done
  print -ru2 "$_rcw_prog: could not lock $RCW_PROJECTS_FILE ($lock exists; remove it if no rproj, rtab, rstart or rstop is running)"
  return 1
}
_rcw_unlock() { rmdir ${RCW_PROJECTS_FILE:A}.lock 2>/dev/null; return 0 }

# _rcw_append <text>: add a line to the projects file (under the lock, and after
# a newline if the file does not end in one). A projects file that does not
# exist yet is created, with its folder: this is the first write.
_rcw_append() {
  [[ -d ${RCW_PROJECTS_FILE:h} ]] || mkdir -p -- ${RCW_PROJECTS_FILE:h} || return 1
  _rcw_lock || return 1
  {
    [[ -s $RCW_PROJECTS_FILE && -n $(tail -c1 $RCW_PROJECTS_FILE) ]] && print >> $RCW_PROJECTS_FILE
    print -r -- "$1" >> $RCW_PROJECTS_FILE
  } always { _rcw_unlock }
}

# This is the awk every rewrite starts with: classify($0) sets `kind` and
# `pname`, and, for a tab line, `tname`, remembering which group a tab line
# belongs to (a group runs from its header to the next column-0 line that is not
# a comment or blank; comments and blank lines change nothing, so they stay where
# they are and never end a group).
#   kind  "single" an `on|off <name> [(<claude>)] = <cwd>` line, pname its name
#         "head"   an `on|off <name> [<layout>] [= <root>]:` line, pname its name
#         "member" an indented `[on|off] <tab> [(<claude>)] = <cwd>` line of a
#                  group: pname the project, tname the tab, tstate its state
#                  word (on when it has none), tind its indentation, tlead the
#                  indentation and state word with its whitespace, tbody the
#                  rest (the part that starts with the name)
#         "skip"   blank or comment;  "other"  anything else
# `rest` is the line without its state word (single, head).
_rcw_awk_common='
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function unclaude(n) { n = trim(n); sub(/[ \t]*\([^()]*\)$/, "", n); return n }
# a trailing [layout] on a name part: sets `lay` to it (empty when none), returns the rest
function unlayout(n,   t) {
  lay = ""; n = trim(n)
  if (match(n, /[ \t]*\[[^][]*\]$/)) {
    t = substr(n, RSTART); gsub(/^[ \t]*\[|\]$/, "", t); lay = t
    n = substr(n, 1, RSTART - 1)
  }
  return n
}
function classify(s,   i, r, w, rr, nm) {
  kind = "other"; pname = ""; tname = ""; rest = ""; tstate = ""; tind = ""; tlead = ""; tbody = ""; lay = ""; hasroot = 0
  if (s ~ /^[ \t]*$/ || s ~ /^[ \t]*#/) { kind = "skip"; return }
  if (s ~ /^[ \t]/) {
    if (grp != "") {
      match(s, /^[ \t]+/); tind = substr(s, 1, RLENGTH); r = substr(s, RLENGTH + 1)
      tstate = "on"; tlead = tind
      if (match(r, /^(on|off)[ \t]+/)) {
        w = substr(r, 1, RLENGTH); rr = substr(r, RLENGTH + 1)
        if (index(rr, " = ")) { tstate = (w ~ /^on/) ? "on" : "off"; tlead = tind w; r = rr }
      }
      tbody = r; i = index(r, " = ")
      if (i) { kind = "member"; pname = grp; tname = unclaude(unlayout(substr(r, 1, i - 1))) }
    }
    return
  }
  grp = ""
  if (s ~ /^(on|off)[ \t]/) {
    rest = s; sub(/^(on|off)[ \t]+/, "", rest)
    if (rest ~ /:[ \t]*$/) {
      r = rest; sub(/[ \t]*:[ \t]*$/, "", r); i = index(r, " = ")
      if (i) { nm = substr(r, 1, i - 1); hasroot = 1 } else nm = r
      kind = "head"; pname = trim(unlayout(nm)); grp = pname; return
    }
    i = index(rest, " = ")
    if (i) { kind = "single"; pname = unclaude(unlayout(substr(rest, 1, i - 1))); return }
  }
}'

# _rcw_rewrite <failure message> <awk program>: run the program, after the
# common part above, over the projects file, with the caller's RPROJ_*
# environment; the file is replaced by the output unless awk failed or printed
# nothing. Every program exits 3 when a line it was asked to change is not there
# (so the edit did not happen), and the caller then reports a failure, never a
# success.
_rcw_rewrite() {
  local target=${RCW_PROJECTS_FILE:A} tmp
  _rcw_lock || return 1
  {
    tmp=$(mktemp "$target.XXXXXX") || return 1
    # a copy first, for the file's mode; its content is overwritten
    cp -p "$target" "$tmp" 2>/dev/null
    awk "$_rcw_awk_common
$2" "$target" > "$tmp"
    if (( $? )) || [[ ! -s $tmp ]]; then
      rm -f "$tmp"
      print -ru2 "$_rcw_prog: $1"
      return 1
    fi
    if cmp -s "$tmp" "$target"; then
      rm -f "$tmp"
    else
      mv -f "$tmp" "$target" || { rm -f "$tmp"; return 1 }
    fi
  } always { _rcw_unlock }
}

# _rcw_set_tab_states <project> <on|off>:<tab> ...: write the state word of those
# tabs' lines. A tab already in the state asked for is not touched (a line with
# no word is on, and stays without one); a line that needs the word gets
# `on  ` or `off ` in front of its name, after its indentation, and nothing else
# on it changes. Fails when any of the tabs' lines is not found.
_rcw_set_tab_states() {
  local proj=$1
  shift
  RPROJ_NAME=$proj RPROJ_WANT=${(pj:\n:)@} \
    _rcw_rewrite "could not update the tabs of $proj in $RCW_PROJECTS_FILE" '
    BEGIN {
      name = ENVIRON["RPROJ_NAME"]
      n = split(ENVIRON["RPROJ_WANT"], W, "\n")
      for (i = 1; i <= n; i++) { j = index(W[i], ":"); want[substr(W[i], j + 1)] = substr(W[i], 1, j - 1) }
    }
    { classify($0) }
    kind == "member" && pname == name && (tname in want) {
      found[tname] = 1
      if (tstate != want[tname]) { print tind sprintf("%-3s ", want[tname]) tbody; next }
    }
    { print }
    END { for (t in want) if (!(t in found)) exit 3 }'
}

# _rcw_set_layout <project> <tab or ""> <layout, or - for none>: write the
# `[layout]` marker of a project's line or header (no tab), or of one tab's
# line. The marker goes after the name and the `(Claude name)`; everything else
# on the line, and every other line, stays as written.
_rcw_set_layout() {
  RPROJ_NAME=$1 RPROJ_TAB=$2 RPROJ_LAYOUT=$3 \
    _rcw_rewrite "could not set the layout of $1${2:+ $2} in $RCW_PROJECTS_FILE" '
    BEGIN { name = ENVIRON["RPROJ_NAME"]; tab = ENVIRON["RPROJ_TAB"]; newl = ENVIRON["RPROJ_LAYOUT"] }
    { classify($0) }
    !done && ((tab == "" && (kind == "single" || kind == "head") && pname == name) || (tab != "" && kind == "member" && pname == name && tname == tab)) {
      done = 1
      if (kind == "member") { pfx = tlead; r = tbody }
      else { match($0, /^(on|off)[ \t]+/); pfx = substr($0, 1, RLENGTH); r = substr($0, RLENGTH + 1) }
      tail = ""
      if (kind == "head") { sub(/[ \t]*:[ \t]*$/, "", r); i = index(r, " = "); if (i) { nm = substr(r, 1, i - 1); tail = substr(r, i) } else nm = r; tail = tail ":" }
      else { i = index(r, " = "); nm = substr(r, 1, i - 1); tail = substr(r, i) }
      nm = unlayout(nm)
      print pfx nm (newl == "-" ? "" : " [" newl "]") tail; next
    }
    { print }
    END { exit done ? 0 : 3 }'
}

# _rcw_set_root <project> <root as written, or - for none> [<tab>:<path as to be
# written> ...]: rewrite a group's header to carry that root (`on Acme [layout] =
# <root>:`), and the paths of the tabs named, which keeps every tab where it is
# when the root moves. Nothing else changes.
_rcw_set_root() {
  local proj=$1 root=$2
  shift 2
  RPROJ_NAME=$proj RPROJ_ROOT=$root RPROJ_PATHS=${(pj:\n:)@} \
    _rcw_rewrite "could not change the root of $proj in $RCW_PROJECTS_FILE" '
    BEGIN {
      name = ENVIRON["RPROJ_NAME"]; root = ENVIRON["RPROJ_ROOT"]
      n = split(ENVIRON["RPROJ_PATHS"], P, "\n")
      for (i = 1; i <= n; i++) { j = index(P[i], ":"); path[substr(P[i], 1, j - 1)] = substr(P[i], j + 1) }
    }
    { classify($0) }
    kind == "head" && pname == name {
      done = 1
      match($0, /^(on|off)[ \t]+/); pfx = substr($0, 1, RLENGTH); r = substr($0, RLENGTH + 1)
      sub(/[ \t]*:[ \t]*$/, "", r); i = index(r, " = "); nm = (i ? substr(r, 1, i - 1) : r)
      print pfx trim(nm) (root == "-" ? "" : " = " root) ":"; next
    }
    kind == "member" && pname == name && (tname in path) {
      found[tname] = 1
      print tlead substr(tbody, 1, index(tbody, " = ") + 2) path[tname]; next
    }
    { print }
    END { if (!done) exit 3; for (t in path) if (!(t in found)) exit 3 }'
}

# --- finding projects and tabs by name; building a tab -----------------------

# _rcw_resolve_project <arg>: print the project <arg> names — exact, else
# case-insensitive, else unique case-insensitive prefix, the typed text always
# taken literally (`zz*` is no pattern). Reads the caller's `defined`.
_rcw_resolve_project() {
  local want=$1
  local -a hits
  if (( ! ${defined[(Ie)$want]} )); then
    # $want is substituted text, so (no glob_subst) literal in these patterns
    hits=(${(M)defined:#(#i)$want})
    (( $#hits )) || hits=(${(M)defined:#(#i)${want}*})
    case $#hits in
      1) want=$hits[1] ;;
      0) print -ru2 "$_rcw_prog: no project '$1' in $RCW_PROJECTS_FILE (rproj --list to see them)"; return 1 ;;
      *) print -ru2 "$_rcw_prog: '$1' is ambiguous: $hits"; return 1 ;;
    esac
  fi
  print -r -- "$want"
}

# _rcw_tabnames <project>: the project's tab names, comma-separated.
_rcw_tabnames() {
  local -a names
  local -i i
  for (( i = 1; i <= $ntabs[$1]; i++ )); do names+=($tabname[${1}:${i}]); done
  print -r -- ${(j:, :)names}
}

# _rcw_resolve_tab <project> <tab>: print the number (file order, from 1) of
# the project's tab <tab> names — exact, else case-insensitive, else unique
# case-insensitive prefix, the typed text taken literally. A single-line
# project has the one tab, named by its Claude name. Reads the caller's tab
# arrays.
_rcw_resolve_tab() {
  local p=$1 want=$2 i mode
  local -a hits
  for mode in exact ci prefix; do
    hits=()
    for (( i = 1; i <= $ntabs[$p]; i++ )); do
      case $mode in
        exact)  [[ $tabname[${p}:${i}] == "$want" ]] ;;
        ci)     [[ ${(L)tabname[${p}:${i}]} == "${(L)want}" ]] ;;
        prefix) [[ ${(L)tabname[${p}:${i}]} == "${(L)want}"* ]] ;;
      esac && hits+=($i)
    done
    (( $#hits == 1 )) && { print -r -- $hits[1]; return 0 }
    (( $#hits > 1 )) && { print -ru2 "$_rcw_prog: '$want' is ambiguous in $p: $(_rcw_tabnames "$p")"; return 1 }
  done
  print -ru2 "$_rcw_prog: no tab '$want' in $p (it has: $(_rcw_tabnames "$p"); rproj -l $p lists them)"
  return 1
}

# _rcw_win_index <session id> <project> <tab number>: print the position a
# tab's window belongs at in the session — after the windows of the tabs
# before it that the session has, so the tabs sit in file order and the user's
# windows after them. Reads the caller's tab arrays.
_rcw_win_index() {
  local -a labels
  local -i j
  for (( j = 1; j < $3; j++ )); do labels+=("$tablabel[${2}:${j}]"); done
  (( $#labels )) || { print 1; return }
  _rcw_rex_json "the windows of session $1" session inspect $1 --json || return 1
  jq -er --argjson ls "$(printf '%s\n' "${labels[@]}" | jq -R . | jq -s .)" \
    '[.windows[]?.label] as $w | 1 + ([$ls[] | select(. as $l | $w | index($l))] | length)' <<<$REPLY
}

# _rcw_place_window <session id> <project> <tab number> <window id>: move a
# tab's new window to its place (see _rcw_win_index); a failure is only said.
_rcw_place_window() {
  local pos
  pos=$(_rcw_win_index $1 "$2" $3) &&
    rex window move $4 -s $1 --index $pos >/dev/null ||
    print -ru2 "$_rcw_prog: could not move the $tabname[${2}:${3}] window to its position${pos:+ $pos} (left last)"
}
