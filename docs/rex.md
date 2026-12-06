# The Rex side

How rex-claude-workspace sits inside Rex: what a project is in Rex's terms,
what Rex's config file has to contain, how the palette actions work, and the
things about Rex that were only found out by running into them. The scripts
themselves are covered in [commands.md](commands.md) (`rproj`, `rtab`,
`rstart`, `rstop`), [projects-file.md](projects-file.md) and
[configuration.md](configuration.md) (the layouts); installing is in
[install.md](install.md); why there is one session per project is in
[session-per-project.md](session-per-project.md).

Written against Rex 1.0 (app 1.0.0, CLI 1.0.1) on macOS.

## What a project is in Rex

Rex's hierarchy is session, window, block. The app shows a window as a tab and
a block as a pane.

| Rex object | What it is here | Its label | Example |
|---|---|---|---|
| session | one project | the project name | `Acme` |
| window (tab) | one template window per tab of the project | the tab name (a one-line project: the Claude name) | `App` |
| block (pane) | one pane of a tab's template window | `<Claude name> <Role>` | `Acme App Main` |

- **Project name** is the key: it is the name in the projects file, what `rproj`
  takes, and the session label the tools look a project up by. A project is
  open exactly when a session with that label exists. Rex also gives each
  session an id (`session:01a2…`); the tools use it once they have found the
  session by label.
- **Tab** is a directory with its own window and conversations. A project
  written as one line has one tab; one written as a header with indented lines
  (`on Acme:` then `App = <cwd>`) has several, in file order. The window is
  labelled with the tab name (`App`), short because the session already says
  `Acme`. For a one-line project the window carries the Claude name, as it
  always did.
- **Claude name** (the "stem") is the project name for a one-line project, and
  `<project> <tab>` (`Acme App`) for a tab of a group, unless the line gives
  another in parentheses: `on blog (My Blog) = <cwd>`,
  `Website (acme.example) = <cwd>`. Each pane carries it plus the pane's role.
- **Role** comes from the tab's layout, a file in `share/layouts/` or your
  `layouts/` folder: `Main` (a Claude pane) and `Shell` in the default
  `main-shell`, `Watch`, `Main`, `Scratch` and `Shell` in
  `watch-main-scratch-shell`.

A Claude pane's label is also the name of the Claude conversation it runs, so
`Acme App Main` in Rex is the conversation Claude calls `Acme App Main`.
Only the conversation name matters to the tools; the pane and tab labels are
for reading. Nothing looks a pane up by its label.

The tools own the windows whose labels are their tabs'. Any other window
you open in a project's session is yours: it is never listed or rebuilt, and
it goes away only when the project is closed, because closing a project kills
its session. Opening a project builds the tabs that are on; a project is opened
and closed as a whole, and remembers which of its tabs were open (see
[session-per-project.md](session-per-project.md)). A tab's state changes only through Toggle Tab… or `rtab`; a tab you close with
Rex's own close button comes back when the project is next opened or rebuilt.

Sessions that are not in the projects file (Rex's own `Onboarding`, anything you
create by hand) are ignored by every tool, `rstop` included.

A project's label is resolved to a full session ID once per command and every
Rex call passes it explicitly. If two sessions carry a project's label, the
commands refuse to touch that project and say so.

## Finding your way around in the app

- **Cmd+K** ("Change Session…") lists the sessions, which is to say the open
  projects.
- **The sidebar** lists every session with its tabs beneath it. Each project
  shows as a header (`Acme`) with one row per tab under it (`Home`, `App`,
  `Website`, ...). It is
  only available when View → Customize View → Toolbar Layout is Left or Right;
  with the layout Above or Below, "Toggle Sidebar" is greyed out and Cmd+K is
  the way to see the list.
- **Cmd+Opt+Left / Right** go to the previous and next tab of the current
  project, and **Cmd+Opt+Up / Down** to the previous and next session, with the
  bindings below. Sessions are in the projects file's order: `rproj` moves a
  newly opened project's session in front of the next open project in the file.
- **Ctrl+Cmd+O** opens the project picker, described next.
- **Ctrl+Cmd+T** opens the tab picker of the current project.

These two are the default keys the installer offers; they are yours to change.

## Rex's config file

Everything on the Rex side is switched on from `~/.config/rex/init.lua`
(`${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua`, or `$REX_CONFIG` when that is
set). One line is needed, the rest are optional:

```lua
dofile("/path/to/rex-claude-workspace/share/rex-actions.lua")
```

`install.sh` writes it for you inside a marked block and offers two default key
bindings, Ctrl+Cmd+O for the project picker and Ctrl+Cmd+T for the tab picker;
what it writes, when it rewrites it and what `--uninstall` removes are in
[install.md](install.md#wiring-rex).

The navigation bindings below are not installed; add the ones you want:

```lua
-- optional: move between a project's tabs, between projects, and between panes
rex.bind("cmd+alt+left",  "client.tab.previous")
rex.bind("cmd+alt+right", "client.tab.next")
rex.bind("cmd+alt+up",    "session.previous")
rex.bind("cmd+alt+down",  "session.next")
rex.bind("cmd+left",  "pane.focus.left")
rex.bind("cmd+right", "pane.focus.right")
rex.bind("cmd+up",    "pane.focus.up")
rex.bind("cmd+down",  "pane.focus.down")
```

After editing the file:

```sh
rex config check     # parses it and reports what it defines; changes nothing
rex config reload    # makes the server read it
```

`rex keymap` lists the bindings the file adds, and `rex actions` the actions
the server offers.

The `dofile` path is the one machine-specific thing in the file. If the repo
moves, that line fails when Rex reads its config, and the actions and their
key stop working until the path is corrected. Running `install.sh` again
notices a path that does not exist and rewrites the block (it asks; `--update`,
so `rupdate`, does it silently); a `dofile` line outside the markers is reported
with the line it should be. The installer prints the reload and restart guidance
only when it changed Rex's config.

A new action appears in the app's command palette only after the Rex app is
restarted; `rex config reload` is enough for the server and for `rex do`.

## The actions

`share/rex-actions.lua` defines ten actions in the command palette's
Projects category. Each is a picker or a prompt in front of one of the
scripts, so everything the script checks and prints applies.

| Action | Palette title | Runs | Asks for |
|---|---|---|---|
| `project_toggle` | Toggle Project… | `rproj <project>` | a project |
| `project_new` | New Project… | `rproj -c <name> [<folder>] [<Claude name>] [--layout <layout>]` | name, folder, the layout, optional Claude name, then a confirmation |
| `project_remove` | Remove Project… | `rproj -x <project>` | a project, then a confirmation |
| `project_add_tab` | Add Tab to Project… | `rproj -a <project> <tab> [<dir> [<Claude name>]]` | a project of tabs or "New project…" (asks its name), then tab name, directory (the project's root when it has one), optional Claude name |
| `project_tab_toggle` | Toggle Tab… | `rtab -p <project> <tab>` | the project (the session the action was run from if it is a project, else an open project of tabs), then a tab |
| `project_rebuild` | Rebuild Project… | `rproj -r <project> [<tab>]` | an open project; for one with several tabs, "All tabs" (the ones that are on) or one |
| `project_claude_name` | Rename Claude Name… | `rproj -n <project> [<tab>] <Claude name>` | a project, for one with several tabs a tab, then the new name |
| `project_open_all` | Open All Projects | `rstart` | nothing |
| `project_close_all` | Close All Projects | `rstop` | a confirmation |
| `project_update` | Update Rex Claude Workspace | `rupdate` | nothing |

Load the file from Rex's config file by its full path (the installer writes
the `dofile` line for you, with the absolute path of the checkout); only that
line is needed, and the bindings are yours to change or delete. An example of
one you can add yourself:

```lua
dofile("/path/to/rex-claude-workspace/share/rex-actions.lua")
rex.bind("ctrl+cmd+o", "project_toggle")
rex.bind("ctrl+cmd+t", "project_tab_toggle")
rex.bind("cmd+shift+n", "project_new")      -- your own addition
```

Three ways to run one:

1. **The key.** Ctrl+Cmd+O opens the Toggle Project picker: open projects
   first, then the rest, each group in alphabetical order. An open project has a star and "open" (plus its tab count, such as "6 of 14 tabs") at the right of its row; a closed project of tabs shows just the count. Pick an
   open project to close it, any other to open it. The last entry, **Manage
   Projects…**, lists the other actions and runs the one picked, so the one
   key reaches everything.
2. **The command palette.** Type part of the title, or "project".
3. **The CLI**, with the answers given as arguments so nothing is asked:

   ```sh
   rex do project_toggle name=blog
   rex do project_new --args '{"name":"demo","dir":"~/code/demo","claude":"Demo App","confirm":true}'
   rex do project_claude_name --args '{"name":"blog","claude":"My Blog"}'
   rex do project_tab_toggle --args '{"name":"acme","tab":"Tutorials"}'
   rex do project_rebuild --args '{"name":"acme","tab":"App"}'
   rex do project_add_tab --args '{"name":"acme","tab":"Api","dir":"~/code/acme/acme-api","claude":"","confirm":true}'
   ```

   `tab` is also an argument of `project_claude_name`. `confirm` is needed only
   when the folder does not exist yet: without it a script is refused rather
   than creating one.

Notes on individual actions:

- **Toggle and New** ask the app to go to the session they opened (a project of
  more than six tabs *on* is opened in the background, below). This
  happens only when the action was run from a key or the palette.
- **New** asks for the name, then the folder: a folder name under the projects
  root (`RCW_PROJECTS_ROOT`; there is no default, a relative one is refused, and the
  prompt says when none is set), or a `~`/full path, or nothing for the project's name. The folder is
  looked up as `rproj --create` does (the first existing `<root>/<name>`, then
  `RCW_PROJECT_DIRS`, else `<root>/<name>` to be created; never the home directory).
  After the folder it offers the layouts (`rproj --layouts`: the default first, marked
  "default", each with its description), unless there is only one; the default
  is not written to the file. The `layout` argument answers it. It then asks for the
  Claude name and always shows what it is about to do, from `rproj --plan`, as a
  picker: **Create <name>** (the folder in `~` form, "exists" or "will be created",
  the layout, the Claude name if it differs, any note about the folder, and
  "new folder" or "existing folder" at the right) or **Cancel**. Nothing is created or
  written before that pick. Run without a person (`rex do ... --args`), the same
  plan is checked: an existing folder goes ahead, a folder that would be created is
  refused unless the argument `confirm` is `true`. **Add Tab** does the same with
  its folder (a tab folder that does not exist is offered for creation)
- **Toggle Tab** turns one tab of a project of tabs off if it is open and on if
  not (`rtab -p <project> <tab>`). The project is the `name` argument, else the
  session the action was run from when that is a project (the list is shown
  even when it has one tab; the last tab that is on says it cannot be closed),
  else a picker of the open projects of tabs; the second picker lists the project's tabs, open
  ones first, each row with a star when the tab is on and "on" or "off" at the right, as the project picker marks open projects. It refuses to
  close a project's last open tab, as `rtab` does. After turning a tab on from a
  key or the palette it asks the app to show it: `session.select` for the
  project and then `client.tab.goto` with the tab's position among the session's
  windows (tabs count from 1); run from the CLI nothing is shown. Arguments:
  `name`, `tab`. The installer offers Ctrl+Cmd+T as the default key, the same
  modifiers as the project picker (not `cmd+shift+t`, which is Rex's own Undo
  Close). It is also in the **Manage Projects…** list.
- **Rebuild** lists open projects only, the one the action was run from first.
  For a project with several tabs a second picker offers **All tabs** (the ones
  that are on; one whose window is missing is built, in file order) or one tab,
  all of them listed, off ones too: picking an off tab builds it and turns it on. It replaces the tab's template
  window, so the Claude panes restart and resume; the window the action was
  run from is skipped, and other windows in the session are left alone. The
  argument `tab` answers the second picker (`""` for all).
- **Add Tab** asks for the project (the projects that have tabs, or **New
  project…**, which asks for a name and makes a closed one with the folder as
  its root), then the tab name, its directory and an optional Claude name. For
  a project with a root the directory prompt starts at the root: empty is the
  root itself, a relative answer is under it. The tab gets its project's layout
  (the `layout` argument gives it its own). A project that is open gets the
  tab's window at once, last in the session. Arguments: `name`, `tab`, `dir`,
  `claude`.
- **Rename Claude Name** asks for a tab too when the project has several, off ones included (the
  `tab` argument) and offers its current Claude name as the starting text. It
  refuses on an open project: close it first. A running
  Claude holds its own name and would write the old one back. See
  [Renaming](#renaming) below.
- **Remove** and **Close All** confirm only when a person ran them (key or
  palette). Given a name as an argument, or run from the CLI, they act at once.
- **Open All and Close All** start the script in the background, because an
  action is stopped after 30 seconds. If it fails right away (within about a
  second) the action reports that; otherwise it says it started and names the
  log, `$TMPDIR/rcw-rstart.log` or `$TMPDIR/rcw-rstop.log`.
- **Update** runs `rupdate`, so updating needs nothing on PATH: the actions call
  every script by full path.
- **Toggle** does the same, for opening a project with more than six tabs on: opening
  takes about half a second per tab (14 tabs: 6 to 13 seconds measured, before
  the claudes themselves start), and an action stopped half way would leave a
  half-built session. It starts `rproj` in the background (log
  `$TMPDIR/rcw-rproj.log`), waits up to five seconds for the session to appear
  and selects it, then answers "opening ... in the background" (or reports the
  failure, if `rproj` failed right away). Smaller
  projects open in the action and report the verdict.

Every action also takes an `env` argument, a table of environment variables
for the script it runs. That is how the actions are tested without touching
real projects:

```sh
rex do project_toggle --args '{"name":"demo","env":{"RCW_PROJECTS_FILE":"/tmp/demo/projects","RCW_HELPER":"/usr/bin/true"}}'
```

## Renaming

There are two names, and they are renamed differently.

- **The project name** is free to change while the project is closed: edit
  the line in the projects file and keep the parenthesised Claude name. If the
  line had none, add the old project name in parentheses, or the conversations
  will not be found.
- **A tab name** is changed by editing its line, while the project is closed;
  its Claude name defaults to `<project> <tab>`, so keep the old one in
  parentheses (or use Rename Claude Name afterwards, which retitles the
  conversations).
- **The Claude name** is changed with Rename Claude Name (or `rproj -n`; for a
  tab of a project of several, `rproj -n <project> <tab> <name>`, written as
  parentheses unless it equals `<project> <tab>`). The
  launcher finds a conversation by looking for its title in Claude's
  transcripts, so the command first rewrites the projects-file line, then adds the
  new title to every transcript whose most recent title is `<old name> <Role>`; if
  that second step fails it says so, and `rproj -n` back to the old name undoes it.
  Doing it by hand, retitle the transcripts before the file, or the next open
  starts three empty conversations.

Moving or renaming a project's directory is a different matter: Claude stores
conversations per directory, so the launcher finds nothing at the new path (a
folder reached through a symlink is fine: it looks under both paths).

A project that is open when its Claude name changes keeps its old tab and pane
labels until it is reopened or rebuilt. For a one-line project `rproj -r` finds
the template window under either the Claude name or the project name; a tab of a
project of several has no such fallback, its window is the one labelled with its
tab name.

## What Rex does on its own

- **Sessions outlive the app.** They belong to Rex's background server
  (`Rex Server`), so quitting and reopening the app leaves every project and
  every running Claude as it was.
- **Rex restores sessions after a server restart,** windows and panes
  included, so the project sessions normally already exist and `rstart` finds
  nothing to do (it builds the ones that are gone from the projects file, for
  instance after `rstop`). It re-resumes Claude Code panes and has built-in
  resume rules that restart a `claude` pane with
  `claude --resume <uuid>`. That resumes by id, not through this package's
  name-based launcher. Whether the two disagree after a `/clear` (which gives
  a conversation a new id) has not been tested; closing and reopening the
  project goes through the launcher and settles it.
- **A flag in `RCW_CLAUDE_ARGS` can stop that resume.** Rex's `claude` rule
  lists the flags it knows, and a Claude started with a flag it does not list
  is not resumed at all: after a server restart its pane comes back as a plain
  shell. `--rc` is one such flag. The server log says so, with
  `program resume record not trusted … reason=flag_not_listed flag=--rc`, and
  `rex block call -b <block> program_resume_records` shows the same reason for
  one pane. Add each such flag to the rule in Rex's config file, then run
  `rex config reload`:

  ```lua
  rex.set("resume.trust.claude.flags.--rc", { "keep", values = "optional" })
  ```

  `values` says how many arguments the flag takes (`"none"`, `1`,
  `"optional"`, `"many"`). Panes that already came back as shells stay that
  way; close and reopen the project to get their conversations back.
- **There is no startup hook** in Rex's config that this package uses, so
  nothing opens the `on` projects when Rex starts. Run Open All Projects (or
  `rstart`) when you want that; with sessions persisting it is rarely needed.

## Things learned the hard way

For whoever next changes `share/rex-actions.lua` or the scripts' use of `rex`.

**The app**

- **A new action needs an app restart to appear in the palette.** After
  `rex config reload` the server offers it at once (`rex actions`, `rex do`),
  but the app keeps the list it loaded. Changes to an action that already
  exists take effect without a restart.
- **Driving the app from the CLI needs Remote Control** (Settings → General),
  which is off by default. Without it `rex do session.select …` fails with
  "Rex.app is not accepting actions", which is why `rproj` from a shell opens a
  project but cannot switch the app to it, and prints a hint instead. Actions
  run from a key or the palette are not affected.
- `rex -C <client> actions` lists the app's own actions (`session.next`,
  `client.palette.toggle`, …). The actions defined in the config file are the
  server's and are listed by plain `rex actions`.

**Lua in the config file**

- **Running programs:** `rex.exec(argv, {env=, timeout=})` only. `io.popen`
  and `os.execute` raise errors.
- **The server's PATH does not include `rex` itself,** nor what a login shell
  adds. The actions run the scripts through `/bin/zsh -lc` and append Rex's own
  install directory to PATH when `rex` is not found.
- **An action gets 30 seconds.** Anything that can run longer has to be
  started detached.
- **`debug.getinfo(1, "S").source` is the bare path,** without the `@` stock
  Lua puts first. The actions file uses it to find the repo it lives in.
- **Prompts** (`rex.ui.pick`, `rex.ui.input`) do not work inside `pcall` or
  inside a `table.sort` comparator. When a prompt cannot be shown (for
  example from `rex do`), `rex.ui.pick` and `rex.ui.input` return no value and a
  reason; a reason of `cancelled` or `timeout` makes an action answer "cancelled",
  and any other reason is reported as an error.
- **`rex.client.queue(action, args)`** asks the app to do something after the
  action returns. It is only meaningful when `ctx.origin` is `key` or
  `palette`; from the CLI it turns a successful action into an error.
- **Unknown arguments are accepted silently** by `rex do`, so a misspelt
  argument name looks like the argument was not given.

**The CLI, as the scripts use it**

- `rex new LABEL --cwd DIR --window LABEL --json -- CMD` creates a session,
  its first window and first pane in one call.
- `rex window move W -s S --index N` moves a window to a position within its
  session.
- `rex session move ID --before ID` orders sessions; `rex kill ID` ends one
  with everything in it.
- `rex block rename` relabels a pane in place, with nothing restarted.

## Not yet known

- Whether `session.undo_close` brings back a session ended with `rex kill`.
- How Rex's built-in `claude` resume rule and the name-based launcher interact
  after a `/clear`, as noted above.
