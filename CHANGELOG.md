**December 2026**

Version 1.0: first public release.

Creating a project or a tab shows what will be created, folder included, and waits for your confirmation.

With a projects root set, a new project needs only a name and its folder is found or created there.

Pane layouts are named files you can add to, chosen per project or per tab, with a simple Main and Shell layout as the default.

Two-Claude layouts ship as well, one stacked (`over-under`) and one side by side (`side-by-side`).

A project of tabs can have a root folder, with its tabs' folders written relative to it.

A project remembers which of its tabs are on and reopens with just those, and `rtab` turns a single tab on or off.

A Toggle Tab… action in the Rex command palette opens or closes one tab of a project.

Each project opens as its own Rex session and is switched on or off with `rproj`, or all at once with `rstart` and `rstop`.

A project can hold several tabs, each with its own directory and its own Claude conversations.

Extra `claude` arguments, such as the model, can be set per pane role.

Named Claude Code conversations resume where they left off, survive `/clear` and are never started twice.

Rex command palette actions toggle, create, remove, rebuild and rename projects, and add tabs to them.

The installer offers default keys for the project and tab pickers, never overrides a key you already use, and updates leave your key bindings alone.

Making the commands available in your terminal is optional, and `link.sh` can do or undo it at any time.

An Update Rex Claude Workspace action in the Rex command palette updates the tools without any command on your PATH.

The installer checks what is needed, writes a starter config and connects the actions to Rex.
