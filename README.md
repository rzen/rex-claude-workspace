# rex-claude-workspace

Open a project and get a ready-made workspace for [Claude Code](https://claude.com/claude-code)
in Rex: one Rex session per project, holding named Claude
sessions that resume where they left off, next to a shell. Toggle projects on
and off from the command line or with Ctrl+Cmd+O.

## Quick start

Requirements: macOS, the Rex app and its `rex` command, Claude Code (`claude`),
zsh, python3, `jq` and git.

```sh
# 1. install (asks a few questions; wires up Rex; say yes to "Make the commands
#    available in your terminal?" to type the commands below)
curl -fsSL https://raw.githubusercontent.com/rzen/rex-claude-workspace/main/bootstrap.sh | sh

# 2. add a project: a name and a folder, shown to you for a yes, then opened
rproj -c notes ~/notes

# 3. toggle it later with `rproj notes`, or press Ctrl+Cmd+O in Rex
```

Run `rex config reload` and restart the Rex app once after installing, so the
new actions show up in its command palette. The commands in this README
(`rproj`, `rtab`, ...) can be typed in a terminal only when they are linked onto
your PATH, which is optional and off by default (see
[docs/install.md](docs/install.md)); otherwise run them as
`<checkout>/bin/rproj` or use the palette actions. A project opens as one
window with these panes, each Claude named `<Project> <Role>` and resumed on
the next open (that is the default `main-shell` layout; see
[Layouts](docs/configuration.md#layouts) for the four-pane one):

```
+---------------------------+
|                           |
|        notes Main         |
|         (claude)          |
|                           |
+---------------------------+
|        notes Shell        |
+---------------------------+
```

## How it works

The projects file is the source of truth. `rproj` toggles its projects on and
off (a project is open when a Rex session labelled with its name exists) and
remembers the state in the file. A project has one tab or several; each tab is a
Rex window in the project's session, and each pane a block. A project is opened
and closed as a whole but remembers which of its tabs were open. The design is
in [docs/session-per-project.md](docs/session-per-project.md), the Rex side in
[docs/rex.md](docs/rex.md).

## Key features

- One Rex session per project, with named Claude panes that resume.
- Projects of several tabs, each tab switched on or off.
- Toggle with `rproj`, `rstart`, `rstop` and `rtab`, from any terminal.
- The projects file is the source of truth, and you can edit it freely.
- Named pane layouts, per project or per tab, with your own in a folder.
- Guarded project creation: a plan is shown and nothing is made until you confirm.
- Extra `claude` arguments per role, such as a different model for Watch.
- Claude conversation names, kept when you rename a project or tab.
- Ten Rex command palette actions, bound by default to Ctrl+Cmd+O and Ctrl+Cmd+T.
- One-line installer that checks prerequisites and wires up Rex.
- Optional command links onto your PATH with `link.sh`.
- Update with `rupdate` or the Update action in the palette.
- A config file for the projects file, directories, layout and arguments.

## Requirements

- macOS and the Rex app, with `rex` on PATH; developed against Rex app 1.0.0 / CLI 1.0.1
- Claude Code (`claude` on PATH for login shells: the panes run `zsh -lc`)
- zsh, python3, `jq`, git

Other systems are untested; the installer warns and continues only if you say so.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/rzen/rex-claude-workspace/main/bootstrap.sh | sh
```

Or from a checkout of your own: `./install.sh`. The installer asks a few
questions, shows a plan and installs only on a yes; linking the commands onto
your PATH is optional. Flags, `link.sh`, wiring Rex, PATH and uninstalling are
in [docs/install.md](docs/install.md).

Update with `rupdate` (or `<checkout>/bin/rupdate`), or run **Update Rex Claude
Workspace** from the Rex command palette; see
[docs/install.md](docs/install.md#updating).

## Documentation

- [docs/install.md](docs/install.md): the installer, linking, PATH, updating
- [docs/commands.md](docs/commands.md): `rproj`, `rtab`, `rstart`, `rstop`, `rsessions`, creating a project
- [docs/projects-file.md](docs/projects-file.md): the projects file format
- [docs/configuration.md](docs/configuration.md): the config file, layouts, arguments per role
- [docs/rex.md](docs/rex.md): the Rex side, the palette actions, Rex's config file
- [docs/session-per-project.md](docs/session-per-project.md): why one session per project

## Caveats

- `libexec/claude_create_or_resume` reads Claude Code's on-disk transcripts (`~/.claude/projects/<slug>/*.jsonl`, `custom-title` records), an undocumented internal format that may change; `rsessions` likewise reads `~/.claude/sessions`.
- Closing a project kills its session: all its panes, and any extra windows you made in it. Claude sessions resume when it reopens; the shell pane's scrollback is gone. A turn in flight when a pane is killed is lost; let panes go idle first.
- Showing a project in the app needs Remote Control (see [docs/commands.md](docs/commands.md)).
- Projects are matched to sessions by exact label. Two sessions with one project's label make `rproj`, `rstart` and `rstop` refuse that project until you rename or kill one.
- `rproj` creates a session and then its panes with separate Rex calls, so a project is visible briefly half built; a failure kills the half-built session.

## Version

`rproj --version` (also `-V`, and `--version` on `rstart`, `rstop` and `install.sh`)
prints `rex-claude-workspace 1.0.0`, the number in the `VERSION` file; in a git
clone that is not exactly at the release tag the short commit hash follows in
parentheses. `rupdate` prints it before and after updating. Changes are listed in
`CHANGELOG.md`.

## License

MIT
