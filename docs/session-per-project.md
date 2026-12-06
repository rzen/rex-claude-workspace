# Design note: one Rex session per project

Status: built (Rex CLI 1.0.1). This note records why the workspace is built as
"one Rex session per project" rather than "one Rex session holding every
project as a tab".

## What it replaced

The obvious first design, and the one the tool had at first, is one Rex session
(`RCW_SESSION`) that is "the workspace", with each project a tab (a Rex window)
in it, built from a pane template (today a layout, `share/layouts/*.layout`). That shape comes from terminal
multiplexers, where you attach to one session at a time. Rex has no such limit.

## What it is now

Each project is its own Rex session, labelled with the project's name. Rex's
hierarchy is session, window (shown as a tab), block (a pane). A project is
open exactly when a session with that label exists. The projects file
(`on|off <name> = <cwd>`, or a header with indented tab lines, each with an optional `on|off`), the pane layouts, `claude_create_or_resume` and
its gate did not change. Panes and their Claude
conversations are both named `<Claude name> <Role>`, where the Claude name is the
project name unless the projects-file line gives another one in parentheses
(`on blog (My Blog) = <cwd>`), so conversations created under a different
name keep resuming; only the conversation name uses it, never a Rex label.

|                  | Tab per project (before)         | Session per project (now)                   |
| ---------------- | -------------------------------- | ------------------------------------------- |
| Sidebar          | one entry, the workspace         | one entry per open project                  |
| Tab bar          | notes, blog, Acme, ...         | that project's own tabs                     |
| Turn project on  | open a tab, move it into place   | create a session with the layout            |
| Turn project off | close the tab                    | kill the session                            |
| Extra tabs       | look like unknown projects       | belong to the project (diff, logs, a shell) |

- Open: `rex new <name> --cwd <cwd> --window <label> -- <pane 1 command>`
  creates the session, its first window and its first pane in one call (the
  label is the project's Claude name for a one-line project, else the name of
  its first tab that is on); the other panes and tabs are added after that. A failure part-way kills the new
  session by ID, and a project whose label already exists is never opened a
  second time.
- Close: mark the project `off` in the file, then `rex kill`. That kills every
  window in the session, extra ones the user made included; that is intended.
- The tool owns only the template windows: one per tab, labelled with the tab's
  name (with the project's Claude name for a project written as one line).
  `rproj -r` rebuilds just those windows and leaves the user's other windows
  alone. `rex window move --to SESSION` can move a window between sessions,
  keeping its programs running, if one is worth saving.
- `rstart` opens every `on` project that is not open; `rstop` kills the
  sessions of the projects in the file and leaves every other session alone.
- Session order: `rex session move --before/--after` places a newly opened
  session before the first open project that follows it in the file, so open
  projects stay in file order. Sessions that are not projects are never moved.
- Switching: the app has `session.next` and `session.previous` actions (which can be
  bound to keys in `~/.config/rex/init.lua`, see `docs/rex.md`) and lists sessions in
  a sidebar only when View, Toolbar Layout is Left or Right. Showing a
  freshly opened project goes through `rex do session.select`, which needs
  Remote Control in Rex's settings (off by default); without it a one-line
  hint is printed.
- Two sessions with one project's label are an error for that project: the
  commands say so and change nothing.
- Gone: `RCW_SESSION`, the single-workspace session lookup, the window
  positioning among projects, and the "last window, session is now empty" case.

## A project may hold several tabs

A project is still one Rex session, but it can consist of several tabs
(windows), each its own directory, its own template window and its own Claude
conversations:

```
on  Acme:
      Home = ~/code/acme/acme-home
      App = ~/code/acme/acme-app
```

A one-line project is a project with one tab. The window is labelled with the
tab name (`App`; the session already says `Acme`), a one-line project's with
its Claude name as before, panes and conversations `<Claude name> <Role>`, where
a tab's Claude name defaults to `<project> <tab>`. The tool owns the windows
whose labels are its tabs; other windows are the user's.
A "tab" in these docs always means a tab within a project.

A project is still opened and closed as a whole, but it remembers which of its
tabs were open. In practice some tabs of a large project are left closed (a
tutorials repo you touch once a month), and every open tab costs: measured on a
64 GB Mac, an idle Claude process took about 250 MB, so a 14-tab project (3
claudes per tab, 42 in all) is about 10.5 GB of a 64 GB machine. So each tab has
its own state in the projects file, `on` or `off` in front of its line (no word
means on, so older files work unchanged), and opening builds only the tabs that
are on, in file order (`opened Acme (2 of 3 tabs)`). The project's own on/off is
independent of that: it still says whether `rstart` opens the project, and the
only per-tab decision is which windows exist when it does.

Two rules keep the marks honest:

- **Closing a project never turns its tabs off.** Closing marks the project off and
  kills the session; the tab marks say what it reopens with.
- **Only an explicit toggle changes a tab's mark** (Toggle Tab… or `rtab`; also
  `rproj -a` for a new tab and `rproj -r <project> <tab>` for an off one). The
  file is the truth: a tab closed with Rex's own close button changes nothing in
  it, so the tab returns the next time the project is opened or rebuilt. Only an
  explicit toggle (`rproj`, `rtab` or the Toggle Tab… action) changes what the file
  says.

`rtab` is the command that turns single tabs on and off (building or closing the
window of an open project, changing only the marks of a closed one). It refuses to
close a project's last open tab, since that is closing the project. Opening
such a project builds the windows one after another and fills them side by side,
which takes 6 to 13 seconds for 14 tabs.

Two more things live in the projects file, per project and per tab, because a
project of many tabs is rarely uniform. A tab's window is built from a **layout**,
a named pane template (`share/layouts/*.layout`, your own in
`~/.config/rex-claude-workspace/layouts/`): a tab's own `[name]` wins over its
project's, which wins over the default (`RCW_LAYOUT`), so a docs tab can be one
claude over a shell while the rest of the project has three claudes. And a group
can have a **root** directory (`on Acme = ~/code/acme:`), so the tabs' paths are
written relative to it (`.`, `app`, `docs`) instead of repeating a long prefix.
Moving a root rewrites those paths so that no tab changes directory: Claude
finds a conversation by directory, and a tab that moved would lose its
conversations.

## Why it is better

- On/off is create/kill. No tab ordering to maintain and no "closed the last
  tab, session is now empty" case.
- The sidebar shows what is open, with per-session activity status, so
  `rproj -l` matters less.
- Tabs are free for use inside a project. Before, any extra tab showed up in
  `rproj -l` as "(not in layout)".
- Restore after a Rex restart is the same either way.
- No single session label to agree on.

## What it costs

- Cmd+Opt+Left/Right moves between tabs; to move between projects a key has to
  be bound to `session.previous` / `session.next` (they have no default
  shortcut).
- Dozens of projects all on means dozens of sidebar entries, about the same as
  that many tabs before, but the order is Rex's (kept in file order by the moves above, not
  guaranteed if the user reorders sessions by hand).
- Closing a project is coarser: it kills everything in the session, extra
  windows included.
- Rex has no layout files that were found, so the projects file and a script to build
  the template window are still needed.

## Still open

- Whether `session.undo_close` covers a killed session is unknown.
