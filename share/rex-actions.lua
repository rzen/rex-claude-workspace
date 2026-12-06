-- rex-actions.lua: Rex actions for rex-claude-workspace. Load it from Rex's
-- config file (~/.config/rex/init.lua) with one line, then `rex config reload`:
--
--   dofile("/path/to/rex-claude-workspace/share/rex-actions.lua")
--
-- It defines these actions, all in the command palette's Projects category and
-- each a picker or prompt in front of one of the scripts, which do the work
-- (so everything they check and print applies):
--
--   project_toggle       "Toggle Project…"          rproj <project>
--   project_new          "New Project…"             rproj -c <name> <dir> [<claude name>] [--layout <layout>]
--   project_remove       "Remove Project…"          rproj -x <project>
--   project_rebuild      "Rebuild Project…"         rproj -r <project> [<tab>]
--   project_claude_name  "Rename Claude Name…"      rproj -n <project> [<tab>] <claude name>
--   project_add_tab      "Add Tab to Project…"      rproj -a <project> <tab> [<dir> [<claude name>]] [--layout <layout>]
--   project_tab_toggle   "Toggle Tab…"              rtab -p <project> <tab>
--   project_open_all     "Open All Projects"        rstart (detached)
--   project_close_all    "Close All Projects"       rstop (detached)
--   project_update       "Update Rex Claude Workspace"  rupdate
--
-- The Toggle Project picker ends with a "Manage Projects…" entry that lists
-- the others and runs the one picked, so a single key reaches everything.
--
-- Suggested bindings, in the config file after the dofile (none is set here):
--
--   rex.bind("ctrl+cmd+o", "project_toggle")
--   rex.bind("ctrl+cmd+t", "project_tab_toggle")
--   rex.bind("cmd+shift+n", "project_new")
--
-- The pickers list the projects file's projects (open ones first, with a star icon
-- and "open" and the tab count at the far end of the row, then the rest, each
-- group in alphabetical order; a tab row has the star when the tab is on and
-- "on" or "off" at the far end; Rebuild lists only the open ones,
-- the project the action was run from first). Toggle Tab asks for a project of
-- tabs only when it cannot tell which: the `name` argument, else the session the
-- action was run from if that is a project (one with a single tab included,
-- whose one row says it cannot be closed), else a picker of the open projects
-- of tabs; then a picker of its tabs, open (on) ones first, starred, and
-- picking one turns it off if it is open, else on. A tab turned on from the
-- palette or a key is then shown in the app (session.select, then client.tab.goto
-- with the tab's position in the session). After opening a project
-- (toggle, new) the action asks the app that ran it to go to the new session.
--
-- Arguments, all optional, for running an action without UI, e.g.
--   rex do project_toggle name=lab
--   rex do project_claude_name --args '{"name":"lab","claude":"Laboratory"}'
--   rex do project_add_tab --args '{"name":"lab","tab":"Api","dir":"~/code/api","claude":""}'
--   name     the project, as rproj resolves it (exact, case-insensitive, prefix)
--   tab      (project_rebuild, project_claude_name, project_add_tab,
--            project_tab_toggle) the tab of a project that has several;
--            project_rebuild takes "" for all of them (those that are on)
--   dir, claude   (project_new) the directory and the Claude name; claude may be empty
--   confirm  (project_new, project_add_tab) true lets a script create a folder
--            that does not exist yet; without it that is refused (an existing
--            folder goes ahead). A person is always shown what will be done
--            (the folder, whether it exists, the layout) and asked first.
--   layout   (project_new, project_add_tab) the layout of the new project or
--            tab, a name from `rproj --layouts`; New Project asks for it (a
--            picker, the default first) unless there is only one layout, and
--            Add Tab never asks: the tab gets its project's
--   claude   (project_claude_name) the new Claude name; (project_add_tab) the
--            new tab's, which may be empty;  dir  (project_add_tab) its directory;
--            for a project with a root the prompt starts at the root, an empty
--            answer is the root itself and a relative one is under it
--   env      a table of environment variables for the script it runs (RCW_PROJECTS_FILE,
--          RCW_HELPER, RCW_CLAUDE_PROJECTS, ...), which is how the actions are
--          tested against a throwaway projects file
-- Escape in a picker or prompt cancels the action.
--
-- The scripts run through a login zsh: the Rex server's own PATH need not have
-- jq (or claude) on it, and a login shell's does, as the claude panes rely on.
-- An action gets 30 seconds and opening a project takes a few (about 0.4 s per
-- tab, with the tabs built side by side), so rstart and rstop, which can take
-- many times that, are started detached (see run_detached) and the action only
-- reports where their log is; so is the opening of a project of more than
-- DETACH_TABS tabs from Toggle.

-- this file is <repo>/share/rex-actions.lua, so rproj is <repo>/bin/rproj
-- (Rex's Lua gives a chunk's source as the bare path; stock Lua puts an @ first)
local here = debug.getinfo(1, "S").source:match("^@?(.*)/share/[^/]*$")
if not here then error("rex-actions.lua: load it by its full path, .../share/rex-actions.lua", 0) end
local bin = here .. "/bin/"

-- Where Rex keeps its own `rex` on macOS. A terminal in Rex has this on PATH,
-- but the server that runs this action does not, and neither does a login
-- shell unless the user linked rex somewhere; it is only added when rex is
-- not found without it.
local rex_dir = (os.getenv("HOME") or "") ..
  "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"

-- the last non-empty line of some output: rproj's verdict, or its complaint
local function last_line(s)
  local last
  for line in (s or ""):gmatch("[^\n]+") do
    if line:match("%S") then last = line end
  end
  return last
end

-- run a script of bin/ (rproj, rtab, rstart, rstop) with the given arguments; returns
-- its result table (see rex.exec). It runs in the home directory, which is
-- where rproj -c looks for a project's directory when it is given none.
local function run_tool(tool, argv, env)
  local cmd = { "/bin/zsh", "-lc", 'command -v rex >/dev/null || PATH=$PATH:$1; shift; cd; exec "$@"', tool, rex_dir, bin .. tool }
  for _, a in ipairs(argv) do cmd[#cmd + 1] = a end
  local res, err = rex.exec(cmd, { env = env, timeout = 25 })
  if not res then error("could not run " .. tool .. ": " .. tostring(err), 0) end
  return res
end
local function run_rproj(argv, env) return run_tool("rproj", argv, env) end
local function run_rtab(argv, env) return run_tool("rtab", argv, env) end

-- start a script of bin/ and return at once, leaving it running: nohup, no
-- stdin, all output to a log file under $TMPDIR, and `&!` (disown) so the
-- login shell that started it does not wait for it or send it a hangup as it
-- exits. The log ends with "--- exit <status>" once the script is done.
-- Returns the log file's path. `argv` are the script's arguments.
local function run_detached(tool, env, argv)
  local script = 'command -v rex >/dev/null || PATH=$PATH:$1; tool=$2; shift 2; cd; ' ..
    'log=${TMPDIR:-/tmp}; log=${log%/}/rcw-$tool.log; ' ..
    'print -r -- "--- $(date) $tool" >$log; nohup /bin/zsh -c \'"$@"; print -r -- "--- exit $?"\' zsh "$@" >>$log 2>&1 </dev/null &!; print -r -- $log'
  local cmd = { "/bin/zsh", "-lc", script, tool, rex_dir, tool, bin .. tool }
  for _, a in ipairs(argv or {}) do cmd[#cmd + 1] = a end
  local res, err = rex.exec(cmd, { env = env, timeout = 25 })
  if not res then error("could not start " .. tool .. ": " .. tostring(err), 0) end
  if not res.ok then error(last_line(res.stderr) or ("could not start " .. tool), 0) end
  return (last_line(res.stdout))
end

-- a detached run that has already failed: raises its complaint (the line
-- before "--- exit <non-zero>" in its log). One that is still running, or is
-- done and succeeded, passes; `wait` is how long to give it first, in seconds.
local function fail_if_failed(tool, log, wait)
  if wait then rex.exec({ "/bin/sleep", tostring(wait) }, { timeout = 10 }) end
  local res = rex.exec({ "/usr/bin/tail", "-n", "20", log }, { timeout = 5 })
  if not res or not res.ok then return end
  local status = res.stdout:match("%-%-%- exit (%d+)%s*$")
  if not status or status == "0" then return end
  local said
  for line in res.stdout:gmatch("[^\n]+") do
    if line:match("%S") and not line:match("^%-%-%- ") then said = line end
  end
  error(said or (tool .. " failed (exit " .. status .. "); see " .. log), 0)
end

-- `rproj -l` prints "  on  <name>" / "  off <name>", then " (<claude name>)"
-- when it differs and "  (<note>)" after two spaces when the file disagrees
-- or the project has several tabs ("(14 tabs)", "(2 of 3 tabs)" when some are off,
-- "(14 tabs; on at next start)").
-- A name holds no parenthesis, so everything from the first " (" on is not part
-- of it; a Claude name follows the name after exactly one space, a note two.
local function projects(env)
  local res = run_rproj({ "-l" }, env)
  if not res.ok then error(last_line(res.stderr) or "rproj -l failed", 0) end
  local list = {}
  for line in res.stdout:gmatch("[^\n]+") do
    local state, rest = line:match("^%s+(o[nf]f?)%s+(.-)%s*$")
    if state == "on" or state == "off" then
      local name = rest:gsub("%s+%(.*$", "")
      local claude = rest:sub(#name + 1):match("^ %(([^()]*)%)")
      local after = rest:sub(#name + 1)
      local tabs_on, tabs = after:match("^%s%s%((%d+) of (%d+) tabs?[;)]")
      if not tabs then tabs = after:match("^%s%s%((%d+) tabs?[;)]"); tabs_on = tabs end
      tabs, tabs_on = tonumber(tabs), tonumber(tabs_on)
      list[#list + 1] = { name = name, on = state == "on", claude = claude or name,
        tabs = tabs or 1, tabs_on = tabs_on or 1, multi = tabs ~= nil }
    end
  end
  -- the picker's order: open projects first, then the rest, each group by
  -- name without regard to case
  table.sort(list, function(a, b)
    if a.on ~= b.on then return a.on end
    local la, lb = a.name:lower(), b.name:lower()
    if la ~= lb then return la < lb end
    return a.name < b.name
  end)
  return list
end

-- the tabs of a project, as `rproj -l <project>` prints them, one tab-separated
-- line each: { { tab =, claude =, cwd =, on = true|false, layout = }, ... } (on
-- is the tab's mark in the projects file, layout the layout it gets)
local function tabs_of(name, env)
  local res = run_rproj({ "-l", name }, env)
  if not res.ok then error(last_line(res.stderr) or "rproj -l failed", 0) end
  local tabs = {}
  for line in res.stdout:gmatch("[^\n]+") do
    -- <tab> <Claude name> <cwd> on|off <layout>; older rproj has no layout, older still no state
    local tab, claude, cwd, state, layout = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t(o[nf]f?)\t([^\t]*)$")
    if not tab then tab, claude, cwd, state = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t(o[nf]f?)$") end
    if not tab then tab, claude, cwd = line:match("^([^\t]*)\t([^\t]*)\t(.*)$") end
    if tab then tabs[#tabs + 1] = { tab = tab, claude = claude, cwd = cwd, on = state ~= "off", layout = layout } end
  end
  return tabs
end

-- the layouts, as `rproj --layouts` prints them (name, description, file; the
-- default first): { { name =, desc = }, ... }. `no_default` is set when the
-- default layout (RCW_LAYOUT) has no file, so the first row is not it.
local function layouts_of(env)
  local res = run_rproj({ "--layouts" }, env)
  if not res.ok then error(last_line(res.stderr) or "rproj --layouts failed", 0) end
  local list = {}
  for line in res.stdout:gmatch("[^\n]+") do
    local name, desc = line:match("^([^\t]+)\t([^\t]*)\t")
    if name then list[#list + 1] = { name = name, desc = desc } end
  end
  list.no_default = (res.stderr or ""):find("does not exist", 1, true) ~= nil
  return list
end

-- a project of tabs' root directory ("" when it has none), from `rproj --root`
local function root_of(name, env)
  local res = run_rproj({ "--root", name }, env)
  if not res.ok then return "" end
  return (res.stdout:gsub("%s+$", ""))
end

-- show a picker over `items` and return the id picked. nil means the person
-- backed out (cancelled or timed out), which an action answers with
-- "cancelled"; anything else that went wrong is an error. Not inside pcall:
-- Rex's UI prompts do not work there.
local function choose(title, placeholder, items)
  local picked, reason = rex.ui.pick{ title = title, placeholder = placeholder, items = items }
  if picked then return picked end
  if reason == "cancelled" or reason == "timeout" then return nil end
  error("could not show the " .. title:lower() .. " list (" .. tostring(reason) .. ")", 0)
end

-- ask for a line of text; same contract as choose (nil: backed out). The text
-- is trimmed, and may be empty.
local function ask(title, placeholder, value)
  local text, reason = rex.ui.input{ title = title, placeholder = placeholder, value = value }
  if text then return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
  if reason == "cancelled" or reason == "timeout" then return nil end
  error("could not ask for input (" .. tostring(reason) .. ")", 0)
end

-- How the pickers draw their rows. A project row has the star icon when the
-- project is open, none when closed, and at the far end (detail) "open" and/or
-- its tab count ("open · 6 of 14 tabs", "14 tabs", "6 of 14 tabs"; nothing for
-- a closed single-line project); the subtitle is only the hint. A tab row has the
-- star when the tab is on, none when off, and "on" or "off" as its detail.
local function tabs_text(p)
  if not p.multi then return nil end
  return (p.tabs_on < p.tabs and (p.tabs_on .. " of " .. p.tabs) or tostring(p.tabs)) .. " tabs"
end
local function project_item(p, hint)
  local parts = {}
  if p.on then parts[#parts + 1] = "open" end
  local t = tabs_text(p)
  if t then parts[#parts + 1] = t end
  return { id = p.name, title = p.name, subtitle = hint, icon = p.on and "star" or nil,
    detail = #parts > 0 and table.concat(parts, " · ") or nil }
end
local function tab_item(t, hint)
  return { id = t.tab, title = t.tab, subtitle = hint, icon = t.on and "star" or nil, detail = t.on and "on" or "off" }
end

-- the project to act on: the `name` argument, else the person's pick from the
-- projects file's projects (those `keep` accepts, when given), each item's hint
-- (subtitle) from sub(p). nil: backed out.
local function pick_project(args, title, placeholder, sub, keep)
  if args.name then return args.name end
  local items = {}
  for _, p in ipairs(projects(args.env)) do
    if not keep or keep(p) then
      items[#items + 1] = project_item(p, sub(p))
    end
  end
  if #items == 0 then error("no projects to choose from", 0) end
  return choose(title, placeholder, items)
end

-- run rproj and return its stdout, or raise its complaint
local function rproj_ok(argv, env)
  local res = run_rproj(argv, env)
  if not res.ok then
    error(last_line(res.stderr) or last_line(res.stdout) or "rproj failed", 0)
  end
  return res.stdout
end

-- the verdict line of rproj's output: the first line that starts with one of the
-- given prefixes, else its last line
local function verdict(out, ...)
  for _, prefix in ipairs({ ... }) do
    local line = out:match("(" .. prefix .. "[^\n]*)")
    if line then return line end
  end
  return last_line(out) or "done"
end

-- rproj says "rproj: opened <project>" with the resolved name; go there. Only
-- when the action was run in the app (palette or key): from the CLI there
-- is no app to ask, and the app refuses the CLI without Remote Control.
-- The request is carried out after the action's run function returns.
local function select_opened(ctx, out)
  local opened = out:match("rproj: opened ([^\n]+)")
  -- a project of several tabs says "opened <name> (14 tabs)"; a name holds no parenthesis
  if opened then opened = opened:gsub("%s*%(.*$", "") end
  if opened and (ctx.origin == "palette" or ctx.origin == "key") then
    local sessions = rex.call("session.list")
    for _, s in ipairs(sessions and sessions.sessions or {}) do
      if s.label == opened then
        pcall(rex.client.queue, "session.select", { session_id = s.session_id })
        break
      end
    end
  end
end

-- the entry of `list` (see projects) that `name` means, as rproj resolves a
-- name: exactly, else without regard to case, else a unique prefix
local function find_project(list, name)
  for _, p in ipairs(list) do if p.name == name then return p end end
  local lower, hit = name:lower(), nil
  for _, p in ipairs(list) do if p.name:lower() == lower then return p end end
  for _, p in ipairs(list) do
    if p.name:lower():sub(1, #lower) == lower then
      if hit then return nil end
      hit = p
    end
  end
  return hit
end

-- shorten the home directory to ~ in a path
local function tilde(path)
  local home = os.getenv("HOME") or ""
  if home ~= "" and path == home then return "~" end
  if home ~= "" and path:sub(1, #home + 1) == home .. "/" then return "~" .. path:sub(#home + 1) end
  return path
end

-- the projects root (RCW_PROJECTS_ROOT), "" when none is set
local function projects_root(env)
  local res = run_rproj({ "--projects-root" }, env)
  if not res.ok then return "" end
  return (res.stdout:gsub("%s+$", ""))
end

-- what rproj would do for `argv` (a --create or --add-tab command), from its
-- `--plan`, which changes nothing: { action =, directory =, folder = "exists" |
-- "new", found =, layout =, claude =, warnings = { ... } }. Raises rproj's
-- reason when it would refuse.
local function plan_of(argv, env)
  local full = {}
  for _, a in ipairs(argv) do full[#full + 1] = a end
  full[#full + 1] = "--plan"
  local plan = { warnings = {} }
  for line in rproj_ok(full, env):gmatch("[^\n]+") do
    local k, v = line:match("^([^\t]+)\t(.*)$")
    if k == "warning" then plan.warnings[#plan.warnings + 1] = v elseif k then plan[k] = v end
  end
  return plan
end

-- the folder a person typed into a prompt: only a folder name, or a full or ~
-- path, is accepted there (a relative path would mean the current directory of
-- a script that has none)
local function check_folder_input(dir)
  -- a leading - would be read by rproj as one of its options
  if dir:match("^%-") then error("a folder name cannot start with '-': '" .. dir .. "' (give a full path instead)", 0) end
  if dir == "" or dir:match("^[/~]") or (not dir:find("/", 1, true) and not dir:match("^%.")) then return end
  error("give a folder name, or a full path (starting with / or ~), not '" .. dir .. "'", 0)
end

-- The go-ahead for creating something, from its plan. A person (palette or key)
-- is always asked, with a picker whose first row says what will be done: the
-- folder (in ~ form) and whether it exists or will be created, the layout, the
-- Claude name when it is not the default, and any note from the plan; the second
-- row cancels. Nothing is created until it is picked. A script (`rex do`) is not
-- asked: an existing folder goes ahead, a folder that would be created is refused
-- unless it passes confirm=true. Returns true to go ahead, false when backed out.
local function go_ahead(ctx, args, plan, title, create, default_claude)
  if ctx.origin ~= "palette" and ctx.origin ~= "key" then
    if plan.folder == "new" and not args.confirm then
      error("this would create the folder " .. tilde(plan.directory) .. "; pass confirm=true to allow that", 0)
    end
    return true
  end
  local parts = { tilde(plan.directory) .. (plan.folder == "new" and " will be created" or " exists"), "layout " .. plan.layout }
  if plan.claude:lower() ~= default_claude:lower() then parts[#parts + 1] = "Claude name " .. plan.claude end
  for _, w in ipairs(plan.warnings) do parts[#parts + 1] = "note: " .. w end
  local picked = choose(title, "Nothing is created until you pick the first row", {
    { id = "yes", title = create, subtitle = table.concat(parts, " · "), icon = "plus",
      detail = plan.folder == "new" and "new folder" or "existing folder" },
    { id = "no", title = "Cancel", subtitle = "change nothing" },
  })
  return picked == "yes"
end

-- A project with more tabs on than this is opened by Toggle in the background:
-- opening takes about half a second per tab (14 tabs: 5 to 13 seconds measured
-- with no real claude, which then start 3 per tab and load the machine), and
-- an action that is stopped at 30 seconds would leave the session half built.
local DETACH_TABS = 6

-- Every action is defined through this, which also keeps it in `defined` (in
-- order), so that one action can offer and run the others.
local defined = {}
local function define(spec)
  defined[#defined + 1] = spec
  rex.action(spec)
end

-- The toggle picker's last entry, and what it leads to: a list of the other
-- actions, the picked one run as if it had been chosen from the palette (same
-- ctx, so it asks what it would ask; only `env` is passed on).
local MANAGE = ":manage"
-- the icons of its rows, where one clearly fits
local MANAGE_ICONS = { project_new = "plus", project_add_tab = "plus", project_claude_name = "tag" }
local function manage(ctx, args)
  local items, by_name = {}, {}
  for _, spec in ipairs(defined) do
    if spec.name ~= "project_toggle" then
      items[#items + 1] = { id = spec.name, title = spec.title, subtitle = spec.description, icon = MANAGE_ICONS[spec.name] }
      by_name[spec.name] = spec
    end
  end
  local picked = choose("Manage Projects", "What to do", items)
  if not picked then return "cancelled" end
  return by_name[picked].run(ctx, { env = args.env })
end

define{
  name        = "project_toggle",
  title       = "Toggle Project…",
  description = "Open a project as its own session, or close it if it is open",
  category    = "Projects",
  keywords    = "project rproj open close session workspace claude",
  args        = { name = "string?", env = "object?" },
  run = function(ctx, args)
    local name = args.name
    if not name then
      -- the projects, then one entry that leads to the other actions, so this
      -- action's key reaches all of them. A project name starts with a letter
      -- or digit, so the entry's id can never be one.
      local items = {}
      for _, p in ipairs(projects(args.env)) do
        items[#items + 1] = project_item(p, p.on and "pick to close" or "pick to open")
      end
      items[#items + 1] = { id = MANAGE, title = "Manage Projects…", icon = "gear", subtitle = "new, add tab, toggle tab, remove, rebuild, rename, open all, close all, update" }
      name = choose("Toggle Project", "Project to open or close", items)
      if not name then return "cancelled" end
      if name == MANAGE then return manage(ctx, args) end
    end
    local p = find_project(projects(args.env), name)
    if p and p.multi and not p.on and p.tabs_on > DETACH_TABS then
      -- start it in the background and go to its session as soon as rproj has
      -- created it (its first call), while the rest of its tabs are still
      -- being built; the log has the verdict
      local log = run_detached("rproj", args.env, { p.name })
      local found
      if ctx.origin == "palette" or ctx.origin == "key" then
        for _ = 1, 10 do
          rex.exec({ "/bin/sleep", "0.5" }, { timeout = 5 })
          for _, s in ipairs((rex.call("session.list") or {}).sessions or {}) do
            if s.label == p.name then found = s.session_id end
          end
          if found then
            pcall(rex.client.queue, "session.select", { session_id = found })
            break
          end
        end
      end
      -- a refusal (a missing folder, a bad layout) comes at once: say so here
      fail_if_failed("rproj", log, not found and 1 or nil)
      return "opening " .. p.name .. " (" .. p.tabs_on .. " tabs) in the background; its output goes to " .. log
    end
    local out = rproj_ok({ name }, args.env)
    select_opened(ctx, out)
    -- the verdict line, not whatever hint rproj printed after it
    return verdict(out, "rproj: opened ", "rproj: closed ")
  end,
}

define{
  name        = "project_new",
  title       = "New Project…",
  description = "Add a project to the projects file and open it as its own session",
  category    = "Projects",
  keywords    = "project rproj new create add open session workspace claude",
  args        = { name = "string?", dir = "string?", claude = "string?", layout = "string?", confirm = "boolean?", env = "object?" },
  run = function(ctx, args)
    local name, dir, claude, layout = args.name, args.dir, args.claude, args.layout
    if not name then
      name = ask("New Project", "Project name (letters, digits, space . _ -)")
      if not name then return "cancelled" end
    end
    if dir == nil then
      local root = projects_root(args.env)
      dir = ask("Folder for " .. name, root ~= ""
        and ("a folder name under " .. tilde(root) .. ", or a full path; empty: " .. name)
        or ("a full path (starting with / or ~); no projects root is set (RCW_PROJECTS_ROOT)"))
      if not dir then return "cancelled" end
      check_folder_input(dir)
    elseif dir:match("^%-") then
      check_folder_input(dir)
    end
    if layout == nil and (ctx.origin == "palette" or ctx.origin == "key") then
      -- the layouts, the default first (skipped when there is only one); the
      -- default is not written to the file, it is what the project gets anyway
      local list = layouts_of(args.env)
      if #list > 1 then
        local items = {}
        for i, l in ipairs(list) do
          items[#items + 1] = { id = l.name, title = l.name, subtitle = l.desc ~= "" and l.desc or nil, detail = (i == 1 and not list.no_default) and "default" or nil }
        end
        local picked = choose("Layout for " .. name, "Pane layout of its tabs", items)
        if not picked then return "cancelled" end
        if list.no_default or picked ~= list[1].name then layout = picked end
      end
    end
    if claude == nil then
      claude = ask("Claude name for " .. name, "Name of its Claude conversations (empty: " .. name .. ")")
      if not claude then return "cancelled" end
    end
    local argv = { "-c", name }
    if dir ~= "" or claude ~= "" then argv[#argv + 1] = dir end
    if claude ~= "" then argv[#argv + 1] = claude end
    if layout and layout ~= "" then argv[#argv + 1] = "--layout"; argv[#argv + 1] = layout end
    -- what it would do, and the go-ahead, before anything is created or written
    local plan = plan_of(argv, args.env)
    if not go_ahead(ctx, args, plan, "Create project " .. name .. "?", "Create " .. name, name) then return "cancelled" end
    argv[#argv + 1] = "--yes"
    local out = rproj_ok(argv, args.env)
    select_opened(ctx, out)
    return verdict(out, "rproj: opened ", "rproj: a Rex session ", "rproj: added ")
  end,
}

define{
  name        = "project_remove",
  title       = "Remove Project…",
  description = "Remove a project from the projects file, closing its session if it is open",
  category    = "Projects",
  keywords    = "project rproj remove delete forget session workspace",
  args        = { name = "string?", env = "object?" },
  run = function(ctx, args)
    local name = pick_project(args, "Remove Project", "Project to remove from the projects file",
      function(p) return p.on and "removing it closes it" or "removes it from the projects file" end)
    if not name then return "cancelled" end
    -- a pick is one keystroke away from the toggle picker's: ask before
    -- removing when a person picked it (a name given as an argument was meant)
    if not args.name then
      local sure = choose("Remove " .. name, "Remove " .. name .. " from the projects file?", {
        { id = "no",  title = "Cancel", subtitle = "keep " .. name },
        { id = "yes", title = "Remove " .. name, subtitle = "drops it from the project list and closes it if open; its files and Claude conversations stay" },
      })
      if sure ~= "yes" then return "cancelled" end
    end
    local out = rproj_ok({ "-x", name }, args.env)
    local lines = {}
    for line in out:gmatch("rproj: [^\n]+") do lines[#lines + 1] = line end
    return #lines > 0 and table.concat(lines, "; ") or verdict(out, "rproj: ")
  end,
}

define{
  name        = "project_rebuild",
  title       = "Rebuild Project…",
  description = "Rebuild an open project's template window from the pane template",
  category    = "Projects",
  keywords    = "project rproj rebuild reconfigure template layout window panes",
  args        = { name = "string?", tab = "string?", env = "object?" },
  run = function(ctx, args)
    local name, byname = args.name, {}
    if not name then
      -- the project this action was run from, if it is one, goes first
      local here_label
      if ctx.session_id then
        local sessions = rex.call("session.list")
        for _, s in ipairs(sessions and sessions.sessions or {}) do
          if s.session_id == ctx.session_id then here_label = s.label end
        end
      end
      local items = {}
      for _, p in ipairs(projects(args.env)) do
        if p.on then
          byname[p.name] = p
          local what = p.multi and "its tabs' windows" or "its window"
          local item = project_item(p, "pick to rebuild " .. what)
          if p.name == here_label then
            item.subtitle = "this session · pick to rebuild " .. what
            table.insert(items, 1, item)
          else
            items[#items + 1] = item
          end
        end
      end
      if #items == 0 then error("no project is open", 0) end
      name = choose("Rebuild Project", "Open project to rebuild from the template", items)
      if not name then return "cancelled" end
    end
    -- a project of several tabs: all of them, or one
    local tab = args.tab
    if tab == nil and not args.name and byname[name] and byname[name].multi then
      local items = { { id = ":all", title = "All tabs", subtitle = "rebuild the tabs that are on, building the ones whose window is missing" } }
      for _, t in ipairs(tabs_of(name, args.env)) do
        items[#items + 1] = tab_item(t, t.on and t.cwd or ("pick to build and turn it on · " .. t.cwd))
      end
      tab = choose("Rebuild " .. name, "Tab to rebuild", items)
      if not tab then return "cancelled" end
      if tab == ":all" then tab = "" end
    end
    local argv = { "-r", name }
    if tab and tab ~= "" then argv[#argv + 1] = tab end
    local out = rproj_ok(argv, args.env)
    return verdict(out, "rproj: rebuilt ", "rproj: ")
  end,
}

define{
  name        = "project_claude_name",
  title       = "Rename Claude Name…",
  description = "Change what a project's Claude conversations, panes and window are called",
  category    = "Projects",
  keywords    = "project rproj rename claude name title conversation retitle",
  args        = { name = "string?", tab = "string?", claude = "string?", env = "object?" },
  run = function(ctx, args)
    local name, current, multi = args.name
    local tab = args.tab
    if not name then
      local items, byname = {}, {}
      for _, p in ipairs(projects(args.env)) do
        byname[p.name] = p
        items[#items + 1] = project_item(p,
          (p.claude ~= p.name and ("Claude name: " .. p.claude) or "Claude name: same as the project")
            .. (p.on and " · close it first" or ""))
      end
      if #items == 0 then error("no projects in the projects file", 0) end
      name = choose("Rename Claude Name", "Project whose Claude name to change", items)
      if not name then return "cancelled" end
      current = byname[name] and byname[name].claude
      multi = byname[name] and byname[name].multi
    end
    -- a project of several tabs: the Claude name belongs to a tab
    if tab == nil and multi then
      local items = {}
      for _, t in ipairs(tabs_of(name, args.env)) do
        items[#items + 1] = tab_item(t, "Claude name: " .. t.claude)
      end
      tab = choose("Rename Claude Name in " .. name, "Tab whose Claude name to change", items)
      if not tab then return "cancelled" end
    end
    local claude = args.claude
    if claude == nil then
      if tab and tab ~= "" then
        for _, t in ipairs(tabs_of(name, args.env)) do
          if t.tab == tab then current = t.claude end
        end
      end
      local label = name .. (tab and tab ~= "" and (" " .. tab) or "")
      claude = ask("New Claude name for " .. label,
        "Current: " .. (current or name), current or name)
      if not claude then return "cancelled" end
    end
    local argv = { "-n", name }
    if tab and tab ~= "" then argv[#argv + 1] = tab end
    argv[#argv + 1] = claude
    return verdict(rproj_ok(argv, args.env), "rproj: ")
  end,
}

-- the "New project…" entry of the Add Tab picker; like MANAGE, never a project name
local NEW_PROJECT = ":new"

define{
  name        = "project_add_tab",
  title       = "Add Tab to Project…",
  description = "Add a tab (its own directory and Claude conversations) to a project, or start a project of tabs",
  category    = "Projects",
  keywords    = "project rproj add tab new directory window claude session workspace",
  args        = { name = "string?", tab = "string?", dir = "string?", claude = "string?", layout = "string?", confirm = "boolean?", env = "object?" },
  run = function(ctx, args)
    local name = args.name
    if not name then
      -- the projects that have tabs (a single-line project has one and cannot
      -- be given more by rproj), then the entry that starts a new one
      local items = {}
      for _, p in ipairs(projects(args.env)) do
        if p.multi then
          items[#items + 1] = project_item(p, p.on and "the tab is built now" or nil)
        end
      end
      items[#items + 1] = { id = NEW_PROJECT, title = "New project…", icon = "plus", subtitle = "a new project of tabs, closed, starting with this tab" }
      name = choose("Add Tab to Project", "Project to add a tab to", items)
      if not name then return "cancelled" end
      if name == NEW_PROJECT then
        name = ask("New Project", "Project name (letters, digits, space . _ -)")
        if not name or name == "" then return "cancelled" end
      end
    end
    local tab, dir, claude = args.tab, args.dir, args.claude
    if tab == nil then
      tab = ask("Tab of " .. name, "Tab name (letters, digits, space . _ -)")
      if not tab or tab == "" then return "cancelled" end
    end
    -- a project with a root: the prompt starts at the root, and an empty answer
    -- is the root itself (rproj is given no path); a relative answer is under it
    -- only for a project that exists under exactly this name (case aside):
    -- rproj --root also takes a unique prefix, and a new project named like the
    -- start of another one must not be offered that one's root
    local root = ""
    for _, p in ipairs(projects(args.env)) do
      if p.name:lower() == name:lower() then root = root_of(p.name, args.env); break end
    end
    if dir == nil then
      if root ~= "" then
        dir = ask("Folder for " .. name .. " " .. tab, "a folder name under the root, or a full path; empty: the root", root)
      else
        local pr = projects_root(args.env)
        dir = ask("Folder for " .. name .. " " .. tab, pr ~= ""
          and ("a folder name under " .. tilde(pr) .. ", or a full path; empty: " .. name)
          or "a full path (starting with / or ~); no projects root is set (RCW_PROJECTS_ROOT)")
      end
      if not dir then return "cancelled" end
      check_folder_input(dir)
    elseif dir:match("^%-") then
      check_folder_input(dir)
    end
    -- a relative path (from a script) is under the root; a folder name is left
    -- for rproj, which puts it under the root too
    if root ~= "" and dir ~= "" and not dir:match("^[/~]") and dir:find("/", 1, true) then dir = root .. "/" .. dir end
    if root ~= "" and dir == root then dir = "" end
    if claude == nil then
      claude = ask("Claude name for " .. name .. " " .. tab, "Name of its Claude conversations (empty: " .. name .. " " .. tab .. ")")
      if not claude then return "cancelled" end
    end
    local argv = { "-a", name, tab }
    if dir ~= "" or claude ~= "" then argv[#argv + 1] = dir end
    if claude ~= "" then argv[#argv + 1] = claude end
    if args.layout and args.layout ~= "" then argv[#argv + 1] = "--layout"; argv[#argv + 1] = args.layout end
    local plan = plan_of(argv, args.env)
    local title, create = "Add tab " .. tab .. " to " .. name .. "?", "Add " .. tab
    if plan.action == "create-project-of-tabs" then title, create = "Create project " .. name .. "?", "Create " .. name .. " with " .. tab end
    if not go_ahead(ctx, args, plan, title, create, name .. " " .. tab) then return "cancelled" end
    argv[#argv + 1] = "--yes"
    local out = rproj_ok(argv, args.env)
    local lines = {}
    for line in out:gmatch("rproj: [^\n]+") do lines[#lines + 1] = line end
    return #lines > 0 and table.concat(lines, "; ") or verdict(out, "rproj: ")
  end,
}

-- the label of the session with this ID, or nil
local function session_label(session_id)
  if not session_id then return nil end
  for _, s in ipairs((rex.call("session.list") or {}).sessions or {}) do
    if s.session_id == session_id then return s.label end
  end
end

-- after a tab was turned on in an open project: show it in the app. Two client
-- actions, queued and carried out after the action returns: session.select, so
-- the app is looking at the project, then client.tab.goto with the tab's
-- position among the session's windows (tabs count from 1). Best effort, and only
-- when the action was run in the app (palette or key).
local function show_tab(ctx, project, tab)
  if ctx.origin ~= "palette" and ctx.origin ~= "key" then return end
  for _, s in ipairs((rex.call("session.list") or {}).sessions or {}) do
    if s.label == project then
      local view = rex.call("session.view", { session_id = s.session_id })
      for i, w in ipairs(view and view.windows or {}) do
        if w.label == tab then
          pcall(rex.client.queue, "session.select", { session_id = s.session_id })
          pcall(rex.client.queue, "client.tab.goto", { index = i })
          return
        end
      end
    end
  end
end

define{
  name        = "project_tab_toggle",
  title       = "Toggle Tab…",
  description = "Close or open one tab of a project of tabs (the project remembers which tabs are open)",
  category    = "Projects",
  keywords    = "project rtab tab toggle open close window hide show claude session workspace",
  args        = { name = "string?", tab = "string?", env = "object?" },
  run = function(ctx, args)
    local name, list = args.name, projects(args.env)
    if not name then
      -- the project this action was run from, whatever its number of tabs;
      -- else (the session is not a project) the open projects to choose from
      local label = session_label(ctx.session_id)
      local here = label and find_project(list, label)
      if here and here.name == label then
        name = here.name
      else
        local items = {}
        for _, p in ipairs(list) do
          if p.multi and p.on then
            items[#items + 1] = project_item(p, "pick to choose a tab")
          end
        end
        if #items == 0 then error("no project of tabs is open", 0) end
        name = choose("Toggle Tab", "Project whose tab to turn on or off", items)
        if not name then return "cancelled" end
      end
    end
    local tab = args.tab
    if tab == nil then
      -- open (on) tabs first and marked, as in the project picker, then the
      -- rest, each group in file order. The list is shown even for a project
      -- with one tab; the last tab that is on cannot be closed, and says so.
      local all = tabs_of(name, args.env)
      local non = 0
      for _, t in ipairs(all) do if t.on then non = non + 1 end end
      local only
      local items, off = {}, {}
      for _, t in ipairs(all) do
        if t.on and non == 1 then
          only = t.tab
          items[#items + 1] = tab_item(t, #all == 1
            and "the project's only tab · it can't be closed"
            or "the only tab that is on · it can't be closed")
        elseif t.on then
          items[#items + 1] = tab_item(t, "pick to close")
        else
          off[#off + 1] = tab_item(t, "pick to open")
        end
      end
      for _, item in ipairs(off) do items[#items + 1] = item end
      if #items == 0 then error("no tabs in " .. name, 0) end
      tab = choose("Toggle Tab of " .. name, #all == 1 and (name .. " has one tab") or "Tab to open or close", items)
      if not tab then return "cancelled" end
      if tab == only then
        return name .. " " .. tab .. " stays open: a project keeps at least one tab (close the project instead)"
      end
    end
    local res = run_rtab({ "-p", name, tab }, args.env)
    if not res.ok then
      error(last_line(res.stderr) or last_line(res.stdout) or "rtab failed", 0)
    end
    local out = res.stdout
    local opened = out:match("rtab: opened ([^\n]+)")
    local p = find_project(list, name)
    if opened and p and opened:sub(1, #p.name + 1) == p.name .. " " then
      show_tab(ctx, p.name, opened:sub(#p.name + 2))
    end
    local lines = {}
    for line in out:gmatch("rtab: [^\n]+") do lines[#lines + 1] = line end
    return #lines > 0 and table.concat(lines, "; ") or verdict(out, "rtab: ")
  end,
}

define{
  name        = "project_open_all",
  title       = "Open All Projects",
  description = "Open every project the projects file marks on (rstart), in the background",
  category    = "Projects",
  keywords    = "project rstart open all start sessions workspace",
  args        = { env = "object?" },
  run = function(ctx, args)
    local log = run_detached("rstart", args.env)
    fail_if_failed("rstart", log, 1)
    return "rstart started in the background; its output goes to " .. log
  end,
}

define{
  name        = "project_close_all",
  title       = "Close All Projects",
  description = "Kill the session of every open project (rstop), in the background",
  category    = "Projects",
  keywords    = "project rstop close all stop kill sessions workspace",
  args        = { env = "object?" },
  run = function(ctx, args)
    -- one keystroke should not end every project: ask first when a person ran
    -- it (the CLI and scripts have no one to ask, and meant it)
    if ctx.origin == "palette" or ctx.origin == "key" then
      local picked = rex.ui.pick{
        title = "Close All Projects",
        placeholder = "Close every open project?",
        items = {
          { id = "no",  title = "Cancel", subtitle = "leave everything open" },
          { id = "yes", title = "Close all projects", subtitle = "kills each project's session; Claude conversations resume when reopened" },
        },
      }
      if picked ~= "yes" then return "cancelled" end
    end
    local log = run_detached("rstop", args.env)
    fail_if_failed("rstop", log, 1)
    return "rstop started in the background; its output goes to " .. log
  end,
}

define{
  name        = "project_update",
  title       = "Update Rex Claude Workspace",
  description = "Fetch the latest version of rex-claude-workspace (rupdate)",
  category    = "Projects",
  keywords    = "project rupdate update upgrade version workspace",
  args        = { env = "object?" },
  run = function(ctx, args)
    local res = run_tool("rupdate", {}, args.env)
    if not res.ok then error(last_line(res.stderr) or last_line(res.stdout) or "rupdate failed", 0) end
    -- rupdate's own verdict, not the installer's prerequisite list after it
    local out = res.stdout or ""
    local fresh = out:match("(rex%-claude%-workspace is up to date)")
    if fresh then return fresh end
    local after = out:match("after:%s*([^\n]+)")
    return "updated to " .. (after or "the latest version") .. " (rex config reload picks up changed actions)"
  end,
}
