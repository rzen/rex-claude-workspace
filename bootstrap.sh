#!/bin/sh
# bootstrap.sh: install or update rex-claude-workspace in one command —
#   curl -fsSL https://raw.githubusercontent.com/rzen/rex-claude-workspace/main/bootstrap.sh | sh
# Flags go to install.sh:
#   curl -fsSL .../bootstrap.sh | sh -s -- --yes --links
# Clones the repo into ${RCW_HOME:-${XDG_DATA_HOME:-~/.local/share}/rex-claude-workspace}
# and runs its install.sh. When the clone is already there it is
# fast-forwarded first (a clone with local changes is left alone), and then:
# when an install was completed before (its config file,
# ${XDG_CONFIG_HOME:-~/.config}/rex-claude-workspace/config, exists) this is an
# update, `install.sh --update`; otherwise (a first run stopped before the end:
# a missing prerequisite, a no at "Proceed?", Ctrl-C) the full install.sh runs
# again. install.sh's questions read the terminal, not the pipe this script
# arrived on. Everything runs from main() on the last line, so a download cut
# short runs nothing.
#   RCW_HOME  where the clone lives
#   RCW_REPO  what to clone (default the GitHub repo)

set -eu

die() { echo "bootstrap: $*" >&2; exit 1; }

# git_runs: whether git is there and runs (on a Mac without the Xcode Command
# Line Tools /usr/bin/git is a stub that only offers to install them)
git_runs() {
  command -v git >/dev/null 2>&1 || return 1
  if [ "$(command -v git)" = /usr/bin/git ] && [ "$(uname -s)" = Darwin ]; then
    xcode-select -p >/dev/null 2>&1 || return 1
  fi
  git --version >/dev/null 2>&1
}

# run_install <args>: the full install.sh, with the terminal for its questions
# (piped in, stdin is this script)
run_install() {
  if [ -t 0 ] || ! (exec </dev/tty) 2>/dev/null; then
    sh "$home/install.sh" "$@"
  else
    sh "$home/install.sh" "$@" </dev/tty
  fi
}

main() {
  repo=${RCW_REPO:-https://github.com/rzen/rex-claude-workspace.git}
  home=${RCW_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/rex-claude-workspace}
  config=${XDG_CONFIG_HOME:-$HOME/.config}/rex-claude-workspace/config

  command -v git >/dev/null 2>&1 || die "needs git (on macOS: xcode-select --install)"
  git_runs || die "git ($(command -v git)) is there but does not run; install the Xcode Command Line Tools: xcode-select --install"

  if [ -e "$home" ]; then
    [ -f "$home/install.sh" ] && [ -f "$home/bin/rproj" ] &&
      [ "$(git -C "$home" rev-parse --show-toplevel 2>/dev/null)" = "$(cd "$home" && pwd -P)" ] ||
      die "$home exists but is not a clone of rex-claude-workspace; move it aside or set RCW_HOME"
    [ -z "$(git -C "$home" status --porcelain --untracked-files=no)" ] ||
      die "$home has local changes; commit or discard them, then run again"
    old=$(git -C "$home" rev-parse HEAD)
    git -C "$home" pull --ff-only --quiet || die "could not update $home (git pull --ff-only failed)"
    new=$(git -C "$home" rev-parse HEAD)
    if [ "$old" = "$new" ]; then
      echo "rex-claude-workspace is up to date ($home)"
    else
      echo "updated $home:"
      git -C "$home" log --oneline "$old..$new" | sed 's/^/  /'
    fi
    # an install that never finished is finished now, not just updated
    if [ -f "$config" ]; then
      sh "$home/install.sh" --update "$@"
    else
      echo "the install in $home was not completed ($config is missing); running the installer"
      run_install "$@"
    fi
    return
  fi

  mkdir -p "$(dirname "$home")"
  git clone --quiet "$repo" "$home" || die "could not clone $repo"
  echo "cloned $repo into $home"
  run_install "$@"
}

main "$@"
