# Configuration

The config file and its settings, the pane layouts, and the claude arguments per role.

## Customizing

Settings live in `${XDG_CONFIG_HOME:-$HOME/.config}/rex-claude-workspace/config`
(zsh, see `examples/config`). A scalar setting already exported in the environment wins over the file; the array settings (`RCW_PROJECT_DIRS`, `RCW_CLAUDE_ARGS`, `RCW_ROLE_ARGS`) come only from the file.

| Variable | Default | Meaning |
| --- | --- | --- |
| `RCW_PROJECTS_FILE` | `<config dir>/projects` | the projects file |
| `RCW_PROJECTS_ROOT` | none | the projects root, the one folder where a project made by name alone goes (`rproj --create blog` is `<root>/blog`); a relative path is refused; not to be confused with a project's own root in the projects file |
| `RCW_PROJECT_DIRS` | none (zsh array) | further places where an existing folder named like the project is looked for, after the projects root |
| `RCW_LAYOUT` | `main-shell` | the default layout: the name of a `<name>.layout` file in `<config dir>/layouts/` or the repo's `share/layouts/` (see [Layouts](#layouts)) |
| `RCW_CLAUDE_ARGS` | none (zsh array) | extra arguments for every claude pane, e.g. `(--rc)` (Rex needs two lines in its config to resume such a pane, see [rex.md](rex.md#what-rex-does-on-its-own), "What Rex does on its own") |
| `RCW_ROLE_ARGS` | none (zsh array of pairs) | extra arguments for the claude panes of one role, e.g. `(Watch "--model sonnet")` starts every Watch pane on Sonnet |
| `RCW_CLAUDE_PROJECTS` | `~/.claude/projects` | Claude Code's transcripts, which `rproj --claude-name` retitles (a test hook) |

### Layouts

Every tab's window is built from a layout, a small pane template in a file
`<name>.layout`: one pane per line, `role kind [direction anchor ratio]`, with
blank lines and whole-line `#` comments ignored. The first comment line is the
layout's description, shown in lists (`rproj --layouts`, the New Project picker).
Four layouts ship in `share/layouts/`:

`main-shell` (the default), one claude with a shell under it:

```
# One claude (Main) with a Shell under it
Main       claude
Shell      shell    below Main 30
```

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

`watch-main-scratch-shell`, three claudes side by side and a shell:

```
Watch      claude
Main       claude   right Watch 67
Scratch    claude   right Main 50
Shell      shell    below Scratch 50
```

`over-under` and `side-by-side`, two claudes and no shell, stacked or next to
each other:

```
Main       claude
Scratch    claude   below Main 50     # side-by-side: right Main 50
```

- **role** is a one-word name (letters, digits, `.`, `_`, `-`). A pane is
  labelled `<Claude name> <Role>`, and a claude pane's Claude conversation has the
  same name, `<Claude name> <Role>` (the Claude name is the project's name, or
  `<project> <tab>` for a tab of a project of tabs, unless the projects file gives
  one). So `notes Main` is both the pane's label and the conversation it resumes.
- **kind** is `claude` (a named, auto-resuming claude) or `shell` (a plain shell).
- The first line is the window's initial pane and has no placement. Each later
  line splits the pane of an earlier role (**anchor**) `right`, `left`, `above` or
  `below`, giving the new pane **ratio** percent (1-99) of the anchor's space.
  Every pane starts in the tab's directory.

**Your own layouts** go in `~/.config/rex-claude-workspace/layouts/<name>.layout`
(`${XDG_CONFIG_HOME:-$HOME/.config}/...`; a name uses letters, digits, `.`, `_`
and `-`). A file of yours with the name of a shipped layout wins over it, so
copying `main-shell.layout` there and editing it changes the default shape and
survives `rupdate`. Unknown kinds, directions or anchors, a duplicate role or a
bad ratio are reported with file and line before anything is created.

**Choosing one.** The default is `RCW_LAYOUT` (config file or environment, shipped
default `main-shell`). A project picks another with `[name]` after its name, and a
tab with `[name]` on its own line; the tab's, else the project's, else the
default wins, so different tabs of one project may differ:

```
on  Acme [watch-main-scratch-shell] = ~/code/acme:
      on  Home = .
      off Docs [main-shell] = docs
```

`rproj --layouts` lists the layouts (name, description and file, the default
first), `rproj --layout <project> [<tab>] <layout>` writes the marker (`-` removes
it) and `rproj -l <project>` shows the layout each tab gets. An unknown layout
name or an invalid layout file stops the project from being opened or rebuilt,
with the layouts there are, before anything is built or closed.

**Changing a layout.** A layout is read when a tab is built: when a project is
opened, and by `rproj -r <project>` (or the Rebuild Project action), which
replaces an open tab's window. An open project keeps its old shape until you
rebuild or reopen it, whether you edited a layout file or changed which layout a
project or tab uses.

**Roles are conversation names.** Claude finds a conversation by its name, so
renaming a role (`Main` to `Primary`) makes the next open start a fresh
conversation `<Claude name> Primary`; the old `<Claude name> Main` stays on disk
but nothing resumes it until a pane with that role is back. Adding a role starts
a new conversation, and dropping one just leaves its conversation unused.

**Arguments per role.** `RCW_CLAUDE_ARGS` adds arguments to every claude pane;
`RCW_ROLE_ARGS` adds them to the claude panes of one role, after those. It is a
zsh array of role and argument pairs (the role must match the layout's
spelling), set in the config file:

```zsh
RCW_ROLE_ARGS=(Watch "--model sonnet" Main "--model opus")
```

starts every Watch pane on Sonnet and every Main pane on Opus, on first start and
on every resume (a model picked with `/model` inside a pane lasts until the pane
next starts). The shipped layouts carry no model flags, and shell panes take
no arguments; the arguments go by role name, in any layout.

`RCW_ROLE_ARGS` reaches a pane only when that pane next starts.
