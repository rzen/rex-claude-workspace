# The projects file

The format of the projects file, the one source of truth for projects, tabs, names, layouts and on/off state.

## The projects file is the source of truth

```
# comments and blank lines are kept
on  notes = ~/notes
off scratch = ~/code/scratch
on  blog (My Blog) = ~/code/blog
on  journal [main-shell] = ~/journal
on  Acme [watch-main-scratch-shell] = ~/code/acme:
      on  Home = .
      # a comment stays where it is
      on  App = app
      off Docs (Acme Manual) [main-shell] = docs
      Site = ~/Sites/acme
```

A line `on|off <name> [(<Claude name>)] [<layout>] = <cwd>` is a project with one tab. A header `on|off <name> [<layout>] [= <root>]:`
makes a project of several: the indented lines after it, `[on|off] <tab> [(<Claude name>)] [<layout>] =
<path>`, are its tabs in order, each with its own directory,
window and conversations. A tab's `on` or `off` says whether it is built when the
project opens; a tab line without one is on (`Site` above), so files written
before tabs had a state keep working. The tools add the word to a tab's line the
first time they have to write its state and change nothing else in the file; the
tab names `on` and `off` are refused, and a project needs at least one tab on to
open (`rtab` turns one on). The group runs until the next line that starts in
column 0 and is not a comment or blank; comments and blank lines, indented or
not, never end it and are kept exactly where they are (`rproj -a` puts a new tab
right after the last tab line). First tab is first in the session, and its cwd
is the session's. A header with no tabs, a relative path in a group without a root, an indented line outside a group, a
repeated tab name (case-insensitive) and a (cwd, Claude name) pair that appears
twice anywhere in the file are errors, reported with their line numbers; nothing
runs until they are fixed. A tab is removed by deleting its line (and closing its
window in Rex).

An optional parenthesised name after a project's or tab's name is the name of its
Claude conversations: `blog` above runs `My Blog Watch`,
`My Blog Main` and `My Blog Scratch`, so conversations created under another
name keep resuming. Without it the
Claude name is the project name, or for a tab `<project> <tab>`: `App` above runs
`Acme App Watch`, `Acme App Main`, `Acme App Scratch`. Panes are
labelled `<Claude name> <Role>`, so a pane shows the name of its conversation.
Windows are labelled with the Claude name for a one-line project and with the tab
name (`App`) for a tab of a project of tabs, the session already saying
`Acme`; the Rex session is always the project name. A Claude name follows
the same character rule as a name, and is added by editing the file (`rproj -l`
shows it, `rproj -l <project>` lists a project's tabs, every rewrite keeps it).
The project's state (`on` or `off`), the project's name (up to the first ` = `, or the header's colon; also the
session's label) and a cwd (`~` is expanded when read, and written for paths
under `$HOME`). A one-line project's folder must be a full path or start with `~/` (or be `~`), else the file fails to load, naming the line; a file with Windows (CRLF) line endings is refused, with the command to convert it. File order is the order open sessions are kept in, and the order
of a project's tabs. Toggling off
marks the project `off` before killing its session (and puts the mark back if the kill
fails); toggling on marks it `on` only after the session is built, so a failed open
leaves the file as it was; neither touches its tabs' marks, which say what the project reopens with.
`rstart` opens exactly the `on` projects, so stop and start reproduces the set.
`rproj` lists a project whose open state disagrees with the file, for example
one killed with Rex's own commands, as `(on at next start)` or `(off at next
start)`; one toggle resyncs it. Edit the file by hand freely. Project and tab names start alphanumeric and use only letters,
digits, space, `.`, `_` and `-` (so never `[` or `]`).

**Root.** A header can carry a root directory, `on Acme = ~/code/acme:` (the trailing colon still marks a header, and `on Acme:` stays valid: no root). A tab's path in such a group is `.` for the root itself, a path under it (`app` is `<root>/app`), or a full or `~` path as before; in a group without a root a relative path is an error naming its line. A one-line project's cwd is its root. `rproj --add-tab <project> <tab>` needs no path when the project has a root (the tab is the root, written `.`), and a path given on the command line is resolved as usual and written relative to the root when it lies under it. `rproj --root <project>` prints the root; `rproj --root <project> <dir>` moves it and rewrites the header and the tab paths that need it, so that every tab keeps the directory it had (Claude finds a conversation by directory); `-` removes the root, writing the relative paths out in full. A new project of tabs made with `rproj --add-tab` (or the Add Tab action's "New project…") gets the folder as its root and the tab as `.`.

**Layouts in the file.** `[name]` after a name (and after its `(Claude name)`) picks the pane layout: a tab's own, else its project's, else the default (see [Layouts](configuration.md#layouts)). `rproj --layout` writes and removes the marker.

**Tab state.** The file is the truth about which tabs a project opens with, and
only an explicit toggle changes a tab's mark: the Toggle Tab… palette action, which
runs `rtab`, `rproj -a` (the new tab is on) and `rproj -r <project> <tab>` on a
tab that is off (it is built and turned on). Closing a project changes only the
project's own mark. Closing a tab with Rex's own close button changes nothing in
the configuration, so that tab returns the next time the project is opened or
rebuilt (`rproj -r <project>` builds every tab marked on); use Toggle Tab… to
turn it off for good. `rproj -l` and `rtab -l` show the file's marks and never
write. A rewrite takes a lock next to the file and replaces it in one step, so
two commands running at once do not lose each other's change.

The file is `~/.config/rex-claude-workspace/projects` (`RCW_PROJECTS_FILE` overrides it).
