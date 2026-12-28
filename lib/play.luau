--!strict
-- Run configurations of the repositories: named commands kept in the plugin's data by the repository, the one
-- selected there, and what was started of them. The split play button beside the Git button starts the selected
-- one, and its arrow opens the configurations and what can be done with them.
local projects = require("./projects")
local t = require("./text")

local WINDOWS = tern.runtime.os == "windows"
local PLACES = { "corner", "below", "tab" } -- where a configuration's block shows, the first unless chosen
local ICONS = { corner = "pip-tr", below = "split-down", tab = "tabs-v" }
local CORNER = { 0.45, 0.4 } -- its size there, as shares of the block it floats over
local BELOW = 0.3 -- its share of the block it splits
local STOP_MS = 5000 -- until the block of a program that ignored Ctrl+C is closed
local PID_MS = 1000 -- until Tern knows the process of a new block

type Config = { name: string, command: string, place: string? }
type Entry = { root: string, configs: { Config }, selected: string? }
-- One started, in the checkout at `root`, which may be a worktree of the repository it is kept for.
type Run = {
	root: string, name: string, place: string, pane: number,
	state: "running" | "done" | "failed",
	stopping: boolean?,
}

local play = {
	changed = (nil :: any) :: () -> (), -- the window's part
}

local runs: { Run } = {}
local mains: { [string]: string } = {} -- by checkout: the key its configurations are kept under

local function key(root: string): string
	local path = projects.normal(root)
	return if WINDOWS then string.lower(path) else path
end

-- All worktrees of a repository have its configurations.
local function main_key(root: string): string
	local known = mains[root]
	if not known then
		known = key(projects.main(root))
		mains[root] = known
	end
	return known
end

local function clean(text: string?): string
	return if text then string.match(text, "^%s*(.-)%s*$") else ""
end

local function all(): { Entry }
	return tern.kv.get("runs") or {}
end

local function index_of(list: { Entry }, root: string): number?
	local at = main_key(root)
	for i, entry in list do
		if key(entry.root) == at then
			return i
		end
	end
	return nil
end

local function find(configs: { Config }, name: string?): number?
	for i, config in configs do
		if config.name == name then
			return i
		end
	end
	return nil
end

local function save(list: { Entry })
	tern.kv.set("runs", if #list > 0 then list else nil)
	play.changed()
end

local function configs_of(root: string): { Config }
	local list = all()
	local at = index_of(list, root)
	return if at then list[at].configs else {}
end

-- The configuration the button runs: the selected one, or the first when none is selected.
local function current(root: string): Config?
	local list = all()
	local at = index_of(list, root)
	local entry = at and list[at]
	return if entry then entry.configs[find(entry.configs, entry.selected) or 1] else nil
end

-- Changes what is stored of the repository around its configuration `name`.
local function change(root: string, name: string, edit: (entry: Entry, at: number) -> ())
	local list = all()
	local index = index_of(list, root)
	local at = index and find(list[index].configs, name)
	if not index or not at then
		return
	end
	edit(list[index], at)
	if #list[index].configs == 0 then
		table.remove(list, index)
	end
	save(list)
end

-- `name`, numbered when a configuration other than the one at `own` has it.
local function free_name(configs: { Config }, name: string, own: number?): string
	local function taken(candidate: string): boolean
		for i, config in configs do
			if i ~= own and string.lower(config.name) == string.lower(candidate) then
				return true
			end
		end
		return false
	end
	local unique, n = name, 2
	while taken(unique) do
		unique, n = `{name} {n}`, n + 1
	end
	return unique
end

-- Saves a new configuration as the selected one.
local function add(root: string, name: string, command: string, place: string?): Config
	local list = all()
	local at = index_of(list, root)
	if not at then
		table.insert(list, { root = projects.normal(projects.main(root)), configs = {} })
		at = #list
	end
	local entry = list[at :: number]
	local config: Config = { name = free_name(entry.configs, name), command = command, place = place }
	table.insert(entry.configs, config)
	entry.selected = config.name
	save(list)
	return config
end

local function run_of(root: string, name: string): Run?
	for _, run in runs do
		if run.name == name and key(run.root) == key(root) then
			return run
		end
	end
	return nil
end

local function run_in(pane: number): Run?
	for _, run in runs do
		if run.pane == pane then
			return run
		end
	end
	return nil
end

local function forget(run: Run)
	local at = table.find(runs, run)
	if at then
		table.remove(runs, at)
	end
end

local function pids(cx: any): { [number]: number }
	local found = {}
	for _, block in cx.agents:list() do -- Tern counts a block with a command among the agents
		found[block.pane] = block.pid
	end
	return found
end

-- Writes down what this window has blocks of: a reload of the plugin ends no program.
local function keep(cx: any)
	local pid, mine = pids(cx), {}
	for _, run in runs do
		if run.state ~= "done" then
			table.insert(mine, { root = run.root, name = run.name, place = run.place, pane = run.pane, pid = pid[run.pane] })
		end
	end
	local kept = tern.kv.get("running") or {}
	kept[cx:window_key()] = if #mine > 0 then mine else nil
	tern.kv.set("running", if next(kept) then kept else nil)
end

-- Takes up what the plugin's last life in this window had started. After a restart of its own Tern puts a plain
-- shell in such a block, which the process tells from the program.
function play.adopt(cx: any)
	local pid = pids(cx)
	for _, old in (tern.kv.get("running") or {})[cx:window_key()] or {} do
		local info = cx.session:pane(old.pane)
		if info and not run_in(old.pane) and (info.exited or (old.pid and pid[old.pane] == old.pid)) then
			table.insert(runs, {
				root = old.root, name = old.name, place = old.place, pane = old.pane,
				state = if info.exited then "failed" else "running",
			})
		end
	end
	play.changed()
end

-- The focused block, or the one it floats over.
local function tiled(cx: any): number?
	local pane = cx.session:focused()
	local tab = pane and cx.session:tab_of(pane)
	local layout = tab and cx.session:layout(tab)
	for _, float in if layout then layout.floats else {} do
		if float.pane == pane then
			return float.over
		end
	end
	return pane
end

-- The split whose second side is `pane`.
local function split_of(node: any, pane: number): number?
	if node.pane then
		return nil
	elseif node[2].pane == pane then
		return node.id
	end
	return split_of(node[1], pane) or split_of(node[2], pane)
end

-- Opens a block with the command as its program, so it starts in its checkout and never in the middle of what
-- some shell was doing. The keys stay where they are.
local function open(cx: any, root: string, config: Config, reveal: boolean): number?
	local launch = { cwd = projects.native(root), command = config.command }
	local under = tiled(cx)
	if under and config.place == "below" then
		local pane = cx.layout:split(under, "down", launch, { focus = false })
		if pane then
			local tab = cx.session:tab_of(pane)
			local split = split_of(cx.session:layout(tab).root, pane)
			if split then
				cx.layout:set_ratio(tab, split, 1 - BELOW)
			end
			return pane
		end
	end
	local pane = cx.layout:new_tab(launch, { focus = reveal })
	if not pane then
		return nil
	elseif under and not config.place and cx.layout:float(pane, under, "tr", { focus = false, size = CORNER }) then
		return pane
	end
	-- A tab, chosen or the last resort beside a block that takes no other.
	cx.layout:name_tab(cx.session:tab_of(pane), config.name)
	return pane
end

-- Brings a running program's block to the user, with the keys.
local function show(cx: any, run: Run)
	local info, under = cx.session:pane(run.pane), tiled(cx)
	if info and info.floating and under and info.tab ~= cx.session:tab_of(under) then
		cx.layout:float(run.pane, under, "tr", { focus = false })
	end
	cx.layout:focus(run.pane)
end

local function start(cx: any, root: string, config: Config)
	local old, reveal = run_of(root, config.name), false
	if old and old.state == "running" then
		show(cx, old)
		return
	elseif old then
		forget(old)
		if cx.session:pane(old.pane) then
			-- What it left from the last time.
			reveal = config.place == "tab" and cx.session:focused() == old.pane
			cx.layout:close(old.pane)
		end
	end
	local pane = open(cx, root, config, reveal)
	if pane then
		table.insert(runs, {
			root = root, name = config.name, place = config.place or PLACES[1], pane = pane, state = "running",
		})
		tern.timer(PID_MS, keep)
	end
	play.changed()
end

local function stop(cx: any, run: Run)
	run.stopping = true
	cx:run(run.pane, "\3")
	tern.timer(STOP_MS, function(cx)
		if run.state == "running" and run_in(run.pane) == run then
			cx.layout:close(run.pane)
		end
	end)
end

-- The program in `pane` ended by itself, or with its block. Tern closes the block after a success.
function play.ended(pane: number, result: string, cx: any)
	local run = run_in(pane)
	if not run or (result ~= "exited" and result ~= "closed") then
		return
	end
	local left = cx.session:pane(pane)
	if result == "closed" or run.stopping then
		forget(run)
		if left then
			cx.layout:close(pane)
		end
	else
		run.state = if left and left.exited ~= 0 then "failed" else "done"
	end
	keep(cx)
	play.changed()
end

-- Tern started the program again in the block it had failed in: its card there offers that.
function play.restarted(pane: number)
	local run = run_in(pane)
	if run and run.state == "failed" then
		run.state = "running"
		tern.timer(PID_MS, keep)
		play.changed()
	end
end

-- The user closed what a failed program had left.
function play.closed(pane: number, cx: any)
	local run = run_in(pane)
	if run and run.state == "failed" then
		forget(run)
		keep(cx)
		play.changed()
	end
end

-- Asks for a configuration's name and command, from `config` when it has them already.
local function ask(cx: any, config: Config?, done: (name: string, command: string, cx: any) -> ())
	cx:prompt({
		value = if config then config.name else t("play.button"),
		placeholder = t("play.name"),
		icon = if config then "pen" else "plus",
	}):next(function(name, _err, cx)
		if clean(name) == "" or not cx then
			return
		end
		cx:prompt({
			value = config and config.command,
			placeholder = t("play.hint"),
			icon = "play",
		}):next(function(command, _err, cx)
			if clean(command) ~= "" and cx then
				done(clean(name), clean(command), cx)
			end
		end)
	end)
end

local function ask_place(cx: any, root: string, config: Config)
	local items = {}
	for _, place in PLACES do
		table.insert(items, {
			label = t("play." .. place),
			icon = ICONS[place],
			current = place == (config.place or PLACES[1]),
			place = place,
		})
	end
	cx:pick({ placeholder = t("play.where"), items = items }):next(function(item)
		if item then
			change(root, config.name, function(entry, at)
				entry.configs[at].place = if item.place == PLACES[1] then nil else item.place
			end)
		end
	end)
end

local function ask_copy(cx: any, items: { any }, root: string)
	cx:pick({ placeholder = t("play.copy"), icon = "copy", items = items }):next(function(item)
		if item then
			add(root, item.label, item.detail, item.place)
		end
	end)
end

local function ask_remove(cx: any, root: string, config: Config)
	cx:pick({
		placeholder = t("desk.delete_title", { name = config.name }),
		icon = "trash",
		items = {
			{ label = t("desk.cancel"), icon = "x" },
			{ label = t("play.remove"), detail = config.command, icon = "trash", go = true },
		},
	}):next(function(item)
		if not item or not item.go then
			return
		end
		change(root, config.name, function(entry, at)
			table.remove(entry.configs, at)
			if entry.selected == config.name and #entry.configs > 0 then
				entry.selected = entry.configs[math.min(at, #entry.configs)].name
			end
		end)
	end)
end

-- Other repositories' configurations, to copy one here.
local function elsewhere(root: string): { any }
	local items = {}
	for _, entry in all() do
		if key(entry.root) ~= main_key(root) then
			local project = projects.get(entry.root)
			for _, config in entry.configs do
				table.insert(items, {
					label = config.name,
					detail = config.command,
					group = if project then project.name else projects.base(entry.root),
					icon = "play",
					place = config.place,
				})
			end
		end
	end
	return items
end

-- Starts the selected configuration, or shows it when it runs; none yet, and one is asked for first.
function play.run(cx: any, root: string)
	local config = current(root)
	if config then
		start(cx, root, config)
	else
		ask(cx, nil, function(name, command, cx)
			start(cx, root, add(root, name, command))
		end)
	end
end

-- The configurations and what can be done with them, in Tern's searchable picker.
function play.menu(cx: any, root: string)
	local config, others = current(root), elsewhere(root)
	local items: { any } = {}
	local function act(id: string, icon: string, run: (cx: any) -> (), detail: string?)
		table.insert(items, { label = t("play." .. id), detail = detail, icon = icon, act = run })
	end
	for _, one in configs_of(root) do
		table.insert(items, {
			label = one.name,
			detail = one.command,
			icon = "play",
			current = config ~= nil and one.name == config.name,
			act = function()
				change(root, one.name, function(entry)
					entry.selected = one.name
				end)
			end,
		})
	end
	for _, run in runs do
		if run.state == "running" and key(run.root) == key(root) then
			act("stop", "stop", function(cx)
				stop(cx, run)
			end, run.name)
		end
	end
	act("add", "plus", function(cx)
		ask(cx, nil, function(name, command)
			add(root, name, command)
		end)
	end)
	if config then
		act("edit", "pen", function(cx)
			ask(cx, config, function(name, command)
				local run = run_of(root, config.name)
				change(root, config.name, function(entry, at)
					name = free_name(entry.configs, name, at)
					entry.configs[at].name, entry.configs[at].command = name, command
					entry.selected = name
					if run then
						run.name = name
					end
				end)
			end)
		end)
		local place = config.place or PLACES[1]
		act("where", ICONS[place], function(cx)
			ask_place(cx, root, config)
		end, t("play." .. place))
	end
	if #others > 0 then
		act("copy", "copy", function(cx)
			ask_copy(cx, others, root)
		end)
	end
	if config then
		act("remove", "trash", function(cx)
			ask_remove(cx, root, config)
		end)
	end
	cx:pick({ placeholder = t("play.run"), icon = "play", items = items }):next(function(item, _err, cx)
		if item and cx then
			item.act(cx)
		end
	end)
end

-- What the split play button shows: the selected configuration and how it is doing, or Run without one.
function play.model(root: string): any
	local config = current(root)
	if not config then
		return { label = t("play.button"), title = t("play.add"), state = "" }
	end
	local run = run_of(root, config.name)
	local state = if run then run.state else ""
	return {
		label = config.name,
		title = t(if state == "running" then "play.show" else "play.run") .. "\n" .. config.command,
		state = state,
		-- What gets a place of its own tends to run all day: nothing turns for that long.
		steady = run ~= nil and run.place ~= PLACES[1],
	}
end

return play
