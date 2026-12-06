# Commands

The daily commands (`rproj`, `rtab`, `rstart`, `rstop`, `rsessions`, `rupdate`) with their flags and examples, and how a project is created.

## Daily use

```sh
rstart                       # open every project marked on that is not open
rproj                        # list projects and which are open
rproj api web                # toggle projects: kill the session if open, else open one
rproj -l acme               # one project's tabs: <tab>, <Claude name>, <cwd>, on|off, <layout>, tab-separated (the file's marks)
rproj -c notes [folder name|path [claude name]] [--layout main-shell] [--plan] [--yes] [--]  # append a single-line project, after showing the plan and asking (see Creating a project, below), and open it
rproj -a acme Api [~/code/acme/acme-api ["Claude name"]] [--layout L]  # add a tab (on) to a project of tabs (a new project, off, rooted at the path, if there is none); built now if it is open; no path: the tab is the root
rproj --root acme [~/code/acme|-]  # print a project of tabs' root, or move it (- removes it); tab paths are rewritten, every tab keeps its directory
rproj --layouts              # the layouts: name, description, file (the default first)
rproj --layout acme [Docs] main-shell  # use that layout for the project or one tab (- inherits again); rproj -r applies it to an open project
rproj -n notes "My Notes"  # rename its Claude conversations (the project must be closed); updates the projects file, then retitles its transcripts
rproj -n acme App "Acme Mobile"  # the same for one tab of a project of tabs
rproj -r acme [App]         # rebuild an open project's template windows (the tabs that are on, or one tab, which is built and turned on if it was off; if a tab fails, the built windows stay and `rproj -r <project> <tab>` is named for each missing one)
rtab Tutorials              # in a project's session: close the Tutorials tab if open, open it if not (several tabs: rtab A B)
rtab -p acme Tutorials      # the same for a named project, from any terminal; a closed project only has its marks changed
rtab -l [-p acme]           # a project's tabs with their state
rproj -x notes               # remove a project (all its tabs) from the projects file; kill its session if open
rstop                        # kill the sessions of all projects in the file (claudes resume on the next rstart)
rsessions [-a]               # Claude sessions for this directory (-a: all)
rupdate                      # update from the git remote and refresh existing links
rproj --version              # rex-claude-workspace 1.0.0 (same for rstart, rstop)
```

There is no command to remove a tab for good: delete its line from the projects file
and close its window in Rex (`rtab` turns a tab off but keeps its line). To give a
single-line project tabs, edit its line into a header (see [projects-file.md](projects-file.md)) by hand.

`rproj` works from any terminal, in or out of a project's session. Toggling off
the project you are sitting in takes your shell with it, so in a batch it is
done last; `rstop` likewise kills the session you are in last. Closing a project
kills its whole session, extra windows included. `--reconfigure` closes only
a tab's template window, builds a fresh one and moves it to the tab's position;
the window your shell sits in is skipped, with what to run from elsewhere, and
the rest are rebuilt. `rtab` likewise refuses to close the window your shell sits
in unless you add `-f`, and then does it last. Opening one project from the command line also
shows it in the app; opening several does not. Open sessions are kept in
projects-file order (`rex session move`), sessions the file does not define are
never touched, and `rproj` lists only the file's projects.

Showing a project in the app uses the client action `session.select`, which
Rex.app performs only with **Remote Control** switched on (Settings, General;
off by default). When it is off, the command says so and tells you to pick the
session in the app's sidebar (visible when View, Toolbar Layout is Left or
Right); nothing else is affected. `session.next` and `session.previous` switch
between sessions and can be bound in `~/.config/rex/init.lua`.

## Creating a project

Creating a project is rare and its steps are easy to get wrong, so `rproj --create`
(and `--add-tab`, and the New Project and Add Tab actions) say what they are about
to do and create nothing until you say yes. The folder is chosen like this:

- nothing given: the project's name is used as a simple name;
- a simple name (no `/`, not starting with `~` or `.`): the first existing
  `<projects root>/<name>`, then `<dir>/<name>` for each `RCW_PROJECT_DIRS` entry,
  else `<projects root>/<name>`, to be created. There is no default projects root:
  with `RCW_PROJECTS_ROOT` unset (or not a full path) and no existing match it is
  refused, saying to give a path or set it;
- anything else is a path (`~`, full, or relative to the current directory on the
  command line; the palette takes a folder name or a `~`/full path), created if it
  is missing. The current directory is never used on its own.

```
$ rproj -c blog
  action     create-project
  name       blog
  directory  /Users/me/code/blog
  folder     new
  found      projects-root
  layout     main-shell
  claude     blog
Create project blog? [y/N] y
rproj: created /Users/me/code/blog
rproj: added blog (/Users/me/code/blog) to /Users/me/.config/rex-claude-workspace/projects
rproj: opened blog
```

`--plan` prints that plan as `key<TAB>value` lines and changes nothing (a refusal,
for a name already in the file or a Claude name already running there, exits
non-zero with the reason); `--yes` skips the question. Without a terminal and
without `--yes` it goes ahead only for a folder that exists and was given as a
path, and otherwise refuses and says to pass `--yes`: it never creates a folder, or
picks one by looking for a name, unasked. A folder that already belongs to another
project or tab is a warning in the plan. The New Project action asks for the name,
the folder (a folder name under the projects root, a full path, or empty for the
name), the layout and the Claude name, and then always shows the plan as a picker:
pick "Create <name>" to go ahead, Cancel to change nothing.

`--` ends the options of `--create` and `--add-tab`, which a name or folder starting
with `-` needs; any other word starting with `-` is refused. `--plan` writes
nothing at all, not even the config folder or the projects file. A folder the
projects file cannot hold is refused: one with a line break, leading or trailing
whitespace, or (for a one-line project) a trailing `:`.

## Options at a glance

- `rproj` toggles any number of projects (exact, case-insensitive or
  unique-prefix names); open sessions are kept in projects-file order and the
  on/off state persists in the file. Works from any terminal, inside the
  project's session or not.
- `rproj --create` appends a single-line project (optionally with a Claude
  name) and opens it; `--add-tab` adds a tab (on) to a project of tabs (or
  starts one, with the folder as its root) and builds it at once if the project
  is open; `--layout` and `--root` set a layout and a root in the file,
  `--layouts` lists the layouts; `--claude-name` renames a closed project's (or
  one tab's) Claude conversations (appending new titles to its transcripts and
  updating the projects file); `--reconfigure` rebuilds an open project's
  template windows, the tabs that are on or one tab (your extra windows
  survive; a tab marked on whose window was closed is built again, one you name
  that is off is built and turned on); `--list <project>` prints its tabs and
  their state for scripts; `--remove` removes a project; `--version` prints the
  version.
- `rtab <tab>...` turns single tabs of a project on and off: the project of the
  session you are in, or `rtab -p <project> ...` from anywhere. An open
  project's window is built at its place or closed; a closed project's marks
  just change. It refuses to close a project's last open tab and the window
  your shell is in (`-f` overrides the second); `rtab -l` lists a project's
  tabs with their state (from the file).
- `rstart` opens every project marked `on` that is not open, with the tabs each
  had; `rstop` kills the sessions of the projects in the file and leaves every
  other session alone. The projects file keeps the on/off state of projects and
  tabs, claudes resume on the next `rstart`.
- `rsessions` lists Claude sessions for a directory (or all).

## Claude panes

- Named Claude Code sessions per pane: `libexec/claude_create_or_resume
  '<Project> Main'` (or `'<Claude name> Main'`, see
  [projects-file.md](projects-file.md)) resumes the conversation whose most
  recent custom title is that name in the directory (looked up under both its
  physical and its symlinked path), or creates it on first use. The name
  survives `/clear`.
- Never two claudes on one session: a duplicate waits briefly, then refuses (a
  `pgrep` over the running claude processes, so it also catches one started by
  hand).
- When a claude exits its pane drops to a login shell instead of closing.
