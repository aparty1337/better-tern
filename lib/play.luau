--!strict
-- Run configurations of the repositories: named commands kept in the plugin's data by the repository's root,
-- the one selected there, and the shell tab each runs in. The split play button beside the Git button starts
-- the selected one, and its arrow opens the configurations and what can be done with them.
local projects = require("./projects")
local t = require("./text")

local WINDOWS = tern.runtime.os == "windows"

type Config = { name: string, command: string }
type Entry = { root: string, configs: { Config }, selected: string? }
type Run = { pane: number, name: string } -- a repository's shell tab, and the configuration started in it

local play = {
	changed = (nil :: any) :: () -> (), -- the window's part
}

local active: { [string]: Run } = {}

local function key(root: string): string
	local path = projects.normal(root)
	return if WINDOWS then string.lower(path) else path
end

local function clean(text: string?): string
	return if text then string.match(text, "^%s*(.-)%s*$") else ""
end

local function all(): { Entry }
	return tern.kv.get("runs") or {}
end

local function index_of(list: { Entry }, root: string): number?
	local at = key(root)
	for i, entry in list do
		if key(entry.root) == at then
			return i
		end
	end
	return nil
end

local function save(list: { Entry })
	tern.kv.set("runs", if #list > 0 then list else nil)
end

-- The stored list and the repository's entry in it, made when `make` and missing.
local function entry_of(root: string, make: boolean): (any, any)
	local list = all()
	local at = index_of(list, root)
	if at then
		return list, list[at]
	end
	if not make then
		return list, nil
	end
	local made = { root = projects.normal(root), configs = {}, selected = nil }
	table.insert(list, made)
	return list, made
end

local function find(configs: { Config }, name: string): number?
	for i, config in configs do
		if config.name == name then
			return i
		end
	end
	return nil
end

local function free_name(configs: { Config }, name: string): string
	local function taken(candidate: string): boolean
		for _, config in configs do
			if string.lower(config.name) == string.lower(candidate) then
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

function play.configs(root: string): { Config }
	local _, entry = entry_of(root, false)
	return if entry then entry.configs else {}
end

-- The configuration the button runs: the selected one, or the first when none is selected.
local function current(root: string): Config?
	local _, entry = entry_of(root, false)
	if not entry or #entry.configs == 0 then
		return nil
	end
	local at = entry.selected and find(entry.configs, entry.selected)
	return entry.configs[at or 1]
end

local function label_of(root: string): string
	local project = projects.get(root)
	return if project then project.name else projects.base(root)
end

-- Other repositories with configurations, for copying one here.
function play.everywhere(except_root: string): { { root: string, name: string, command: string } }
	local out = {}
	for _, entry in all() do
		if key(entry.root) ~= key(except_root) then
			for _, config in entry.configs do
				table.insert(out, { root = entry.root, name = config.name, command = config.command })
			end
		end
	end
	return out
end

-- Saves a new configuration as the selected one.
function play.add(root: string, name: string, command: string): Config?
	name, command = clean(name), clean(command)
	if name == "" or command == "" then
		return nil
	end
	local list, entry = entry_of(root, true)
	local config = { name = free_name(entry.configs, name), command = command }
	table.insert(entry.configs, config)
	entry.selected = config.name
	save(list)
	play.changed()
	return config
end

function play.select(root: string, name: string)
	local list, entry = entry_of(root, false)
	if not entry or not find(entry.configs, name) or entry.selected == name then
		return
	end
	entry.selected = name
	save(list)
	play.changed()
end

-- Changes a configuration in place; blank values leave everything as it was.
function play.update(root: string, old: string, name: string, command: string)
	name, command = clean(name), clean(command)
	local list, entry = entry_of(root, false)
	if not entry or name == "" or command == "" then
		return
	end
	local at = find(entry.configs, old)
	if not at then
		return
	end
	local others = {}
	for i, config in entry.configs do
		if i ~= at then
			table.insert(others, config)
		end
	end
	local unique = free_name(others, name)
	entry.configs[at].name, entry.configs[at].command = unique, command
	if entry.selected == old then
		entry.selected = unique
	end
	local run = active[key(root)]
	if run and run.name == old then
		run.name = unique
	end
	save(list)
	play.changed()
end

-- Forgets a configuration; the selected one falls to its neighbour.
function play.remove(root: string, name: string)
	local list, entry = entry_of(root, false)
	if not entry then
		return
	end
	local at = find(entry.configs, name)
	if not at then
		return
	end
	table.remove(entry.configs, at)
	if entry.selected == name then
		entry.selected = nil
	end
	if #entry.configs == 0 then
		table.remove(list, index_of(list, root) :: number)
	elseif not entry.selected or not find(entry.configs, entry.selected) then
		entry.selected = entry.configs[math.min(at, #entry.configs)].name
	end
	save(list)
	play.changed()
end

function play.copy(from_root: string, name: string, to_root: string): Config?
	local _, source = entry_of(from_root, false)
	if not source then
		return nil
	end
	local at = find(source.configs, name)
	if not at then
		return nil
	end
	return play.add(to_root, source.configs[at].name, source.configs[at].command)
end

-- Types `command` once the pane's shell shows its prompt, or after a while in one that doesn't report one.
local function type_command(pane: number, command: string, waited: number)
	tern.timer(100, function(cx)
		local info = cx.session:pane(pane)
		if not info then
			return
		elseif info.at_prompt or waited >= 8000 then
			pcall(function()
				cx:run(pane, command .. "\r")
			end)
		else
			type_command(pane, command, waited + 100)
		end
	end)
end

-- Runs a configuration in the repository's tab, opening one on the first run and reusing it after.
function play.start(cx: any, root: string, config: Config)
	local k = key(root)
	local run = active[k]
	if run then
		local info = cx.session:pane(run.pane)
		if info then
			cx.layout:focus(run.pane)
			if info.at_prompt and not info.busy then
				active[k] = { pane = run.pane, name = config.name }
				pcall(function()
					cx:run(run.pane, config.command .. "\r")
				end)
				return
			elseif run.name ~= config.name then
				pcall(function()
					cx:run(run.pane, "\3")
				end)
				active[k] = { pane = run.pane, name = config.name }
				type_command(run.pane, config.command, 0)
			end
			return
		end
		active[k] = nil
	end
	local made = cx.layout:new_tab({ cwd = projects.native(root) })
	if not made then
		return
	end
	active[k] = { pane = made, name = config.name }
	type_command(made, config.command, 0)
end

-- Asks for a new configuration, in two steps; `and_run` starts it right after.
local function prompt_add(cx: any, root: string, and_run: boolean?)
	cx:prompt({
		value = tern.i18n.t("play.button"),
		placeholder = t("play.name"),
		icon = "plus",
	}):next(function(name, _err, fresh)
		local clean_name = clean(name)
		if not name or not fresh or clean_name == "" then
			return
		end
		fresh:prompt({
			placeholder = t("play.hint"),
			icon = "play",
		}):next(function(command, _err, last)
			if not command or not last then
				return
			end
			local made = play.add(root, clean_name, command)
			if made and and_run then
				play.start(last, root, made)
			end
		end)
	end)
end

local function prompt_edit(cx: any, root: string, config: Config)
	cx:prompt({
		value = config.name,
		placeholder = t("play.name"),
		icon = "brush-pen",
	}):next(function(name, _err, fresh)
		local clean_name = clean(name)
		if not name or not fresh or clean_name == "" then
			return
		end
		fresh:prompt({
			value = config.command,
			placeholder = t("play.hint"),
			icon = "play",
		}):next(function(command, _err, last)
			if command and last then
				play.update(root, config.name, clean_name, command)
			end
		end)
	end)
end

local function prompt_copy(cx: any, root: string)
	local items = {}
	for _, one in play.everywhere(root) do
		table.insert(items, {
			label = one.name,
			detail = one.command,
			group = label_of(one.root),
			icon = "play",
			from = one.root,
			config = one.name,
		})
	end
	if #items == 0 then
		return
	end
	cx:pick({ placeholder = t("play.copy"), items = items }):next(function(item, _err, fresh)
		if item and fresh then
			play.copy(item.from, item.config, root)
		end
	end)
end

-- Starts the selected configuration; none yet, and one is asked for first.
function play.run(cx: any, root: string)
	local config = current(root)
	if config then
		play.start(cx, root, config)
	else
		prompt_add(cx, root, true)
	end
end

-- Stops the script running in its tab; the shell stays.
function play.stop(cx: any, root: string)
	local k = key(root)
	local run = active[k]
	if not run then
		return
	end
	if not cx.session:pane(run.pane) then
		active[k] = nil
		play.changed()
		return
	end
	pcall(function()
		cx:run(run.pane, "\3")
	end)
end

-- A closed block is no longer the one to focus or stop.
function play.closed(pane: number)
	local found = false
	for k, run in active do
		if run.pane == pane then
			active[k] = nil
			found = true
		end
	end
	if found then
		play.changed()
	end
end

local function running(cx: any, root: string): boolean
	local run = active[key(root)]
	if not run then
		return false
	end
	local info = cx.session:pane(run.pane)
	return info ~= nil and not (info.at_prompt and not info.busy)
end

-- The configurations and what can be done with them, in Tern's searchable picker.
function play.menu(cx: any, root: string)
	local config = current(root)
	local items: { any } = {}
	for _, one in play.configs(root) do
		table.insert(items, {
			label = one.name,
			detail = one.command,
			icon = "play",
			current = config ~= nil and one.name == config.name,
			config = one.name,
		})
	end
	table.insert(items, { label = t("play.add"), icon = "plus", act = "add" })
	if config then
		table.insert(items, { label = t("play.edit"), icon = "brush-pen", act = "edit" })
		table.insert(items, { label = t("play.remove"), icon = "trash", act = "remove" })
	end
	if #play.everywhere(root) > 0 then
		table.insert(items, { label = t("play.copy"), icon = "copy", act = "copy" })
	end
	if running(cx, root) then
		table.insert(items, { label = t("play.stop"), icon = "stop", act = "stop" })
	end
	cx:pick({ placeholder = t("play.run"), items = items }):next(function(item, _err, fresh)
		if not item or not fresh then
			return
		elseif item.act == "add" then
			prompt_add(fresh, root, false)
		elseif item.act == "edit" then
			local now = current(root)
			if now then
				prompt_edit(fresh, root, now)
			end
		elseif item.act == "remove" then
			local now = current(root)
			if now then
				play.remove(root, now.name)
			end
		elseif item.act == "copy" then
			prompt_copy(fresh, root)
		elseif item.act == "stop" then
			play.stop(fresh, root)
		elseif item.config then
			play.select(root, item.config)
		end
	end)
end

-- What the split play button shows: the selected configuration's name, or Run without one.
function play.model(root: string): any
	local config = current(root)
	if config then
		return {
			label = config.name,
			title = t("play.run") .. "\n" .. config.command,
		}
	end
	return { label = t("play.button"), title = t("play.add") }
end

return play
