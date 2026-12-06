# Installing and updating

Everything about installing rex-claude-workspace (the installer, its flags and questions, linking the commands, wiring Rex, PATH, uninstalling) and about updating it.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/rzen/rex-claude-workspace/main/bootstrap.sh | sh
```

This clones the repo into `${XDG_DATA_HOME:-~/.local/share}/rex-claude-workspace`
(`RCW_HOME` overrides) and runs its `install.sh`, which asks its questions on
the terminal. Pass installer flags after `sh -s --`, e.g.
`... | sh -s -- --yes --links`. Run again, it updates an install that
completed (its config file exists); after one that did not finish (a missing
prerequisite, a no at "Proceed?") it runs the full installer again.

Or from a checkout of your own (a linked command points into it, so edits there
are live):

```sh
./install.sh                    # asks for locations, shows a plan, asks "Proceed?"
./install.sh --yes              # no questions: defaults; links nothing
./install.sh --yes --links      # ...and link the commands into ~/.local/bin
./install.sh --prefix DIR       # link the commands into DIR (implies --links)
./install.sh --yes --links --path   # ...and add the bin directory to PATH in ~/.zprofile
./install.sh --yes --no-rex     # ...and leave Rex's config file alone
./install.sh --yes --no-keys    # ...wire the actions but bind no keys
./install.sh --uninstall        # removes the links into this repo and the Rex config block
./install.sh --uninstall --no-rex   # ...but leave Rex's config alone
./install.sh --version
```

Links can also be made, refreshed or removed at any later time:

```sh
./link.sh [--prefix DIR]        # link the commands (default ~/.local/bin)
./link.sh --check               # which names are free, already ours, or taken
./link.sh --remove              # remove the links into this checkout
```

The installer first checks the prerequisites and reports each one: macOS, zsh,
python3, jq and git (missing ones stop it, with how to install them), `rex` and
its version (a warning when it is older than 1.0 or the version cannot be read),
and `claude` (a warning when missing).

It then asks a few questions. First it shows which command names are free or
taken (`link.sh --check`) and asks "Make the commands available in your
terminal?" (default no). Only on a yes does it ask for the bin directory
(`~/.local/bin`, Enter accepts it) and, if that directory is not on a login
shell's PATH, whether to add it to `~/.zprofile` (default no). Linking is
optional because nothing needs it: the palette actions and keys, and the Claude
panes, run the commands by full path, and names like `rproj` can collide with
other commands. Not linked, you run `<checkout>/bin/rproj` and so on. Then it
asks for the projects root (see [configuration.md](configuration.md); no
default, Enter leaves it unset) and whether to wire Rex (yes). It shows the plan and installs only on a yes. It
creates `~/.config/rex-claude-workspace/config` and the projects file (one
`Home` project at `~`), each only if absent. Run without a terminal (CI) it
behaves like `--yes`, which links nothing unless `--links` or `--prefix` says so.

`link.sh` does the linking. It never replaces a regular file, nor a symlink that
points somewhere else that still exists; it skips it with a message. A dangling
link named like one of the commands (the checkout moved) is replaced. It prints
the PATH line to add and never edits `~/.zprofile` itself (`--path` on the
installer does). `--uninstall` removes only links that point into this repo. Links never replace
a file or link that is not ours, so a bin directory can be shared.

## Wiring Rex

On a fresh install the installer appends one line to Rex's config file, between
`rex-claude-workspace` marker comments (`--no-rex` skips it, `--uninstall`
removes the block), using the absolute path of the checkout it ran from; for a
`bootstrap.sh` install that is
`${XDG_DATA_HOME:-~/.local/share}/rex-claude-workspace` (`RCW_HOME` overrides):

```lua
-- >>> rex-claude-workspace >>>
dofile("/path/to/rex-claude-workspace/share/rex-actions.lua")
-- <<< rex-claude-workspace <<<
```

After a yes (`--no-keys` skips it) the installer also adds two default key
bindings below the block, each only if, outside comments, no string in the file
is that key (any modifier order or synonym, such as `command`/`cmd` or
`control`/`ctrl`) and no string is the action's name; otherwise the installer
says the key is "already used" and leaves it:

```lua
rex.bind("ctrl+cmd+o", "project_toggle")
rex.bind("ctrl+cmd+t", "project_tab_toggle")
```

These two lines are yours: change the keys or delete them. No later install or
update touches bindings; an update rewrites only the marked block, and only when
the path it names no longer exists or an older version wrote it differently. A
block that names another checkout which still exists is left alone by
`--update`; an interactive install asks whether to switch (default no). A file
without exactly one begin and one end marker, in that order, is never touched;
the installer says what it found. Files with CRLF line endings are handled, and
`--uninstall --no-rex` leaves Rex's config alone.

The installer writes to `$REX_CONFIG` when that is set (as Rex reads it), else
`~/.config/rex/init.lua` (created if absent). If the file loads
`rex-actions.lua` without the markers, it changes nothing and says so; if that
path does not exist it prints the line it should be. It then runs
`rex config check` on the file and reports a failure without stopping. It does
not run `rex config reload`: when it changed the file it says to run it yourself
and restart the Rex app once, since a new action shows up in the palette only
after a restart. `--uninstall` removes the marked block and a default binding
you have not changed; other bindings of these actions are listed for you to
remove.

The actions themselves, the optional navigation keys and how to check and
reload the file are in [rex.md](rex.md#rexs-config-file).

## PATH

The one thing that must be on PATH is `claude`, for a login shell:
the panes run `zsh -lc`, so having it only in `~/.zshrc` is not enough. The
installer checks that. The bin directory does not need to be on PATH: the Rex
actions and the panes call the commands by full path. It matters only if you
chose to link the commands to type them in a terminal; then `link.sh` (and the
installer, which offers to add the line to `~/.zprofile`, or `--path`) tells you
what to add.

## Updating

```sh
rupdate                       # if the commands are linked
<checkout>/bin/rupdate        # if not
```

Or run **Update Rex Claude Workspace** from the Rex command palette
(`project_update`), which needs nothing on PATH. It prints the version before and
after, fast-forwards the checkout and refreshes the links that already exist
(a command added since gets linked beside them, links to removed ones are
cleaned up, a moved checkout's links are repointed); it never creates links
where there are none. `rupdate` typed through
a link refreshes the links in that link's directory; run from the checkout's own
`bin/` it uses `~/.local/bin`. Re-running the curl one-liner does the same once
an install has completed. Your config, projects file and layouts are never
replaced. In Rex's config only the installer's marked block is ever rewritten,
and only when the path it names no longer exists; key bindings and everything
else there are left alone. A checkout with
uncommitted changes is left alone. Open projects keep their shape until reopened
(`rproj -r <project>` rebuilds one's template window).
