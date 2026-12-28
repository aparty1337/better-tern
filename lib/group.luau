--!strict
-- Moves tabs into the session of their project. A session the plugin made for a project gives up its tabs,
-- and so does Tern's starting one; a session made by hand keeps them. The command in the palette takes tabs
-- from any unlocked session.
local projects = require("./projects")
local t = require("./text")

local STARTER = "Default" -- Tern's own first session (session.rs DEFAULT_SPACE)

local function first(node: any): number
	while not node.pane do
		node = node[1]
	end
	return node.pane
end

-- `first(node)` already stands in the new tab; brings the rest of the tree beside it.
local function regrow(cx: any, node: any)
	if node.pane then
		return
	end
	cx.layout:move(first(node[2]), first(node[1]), node.split, { focus = false })
	regrow(cx, node[1])
	regrow(cx, node[2])
end

local function copy_ratios(cx: any, tab: number, from: any, to: any)
	if from.pane or to.pane then
		return
	end
	cx.layout:set_ratio(tab, to.id, from.ratio)
	copy_ratios(cx, tab, from[1], to[1])
	copy_ratios(cx, tab, from[2], to[2])
end

local function move_tab(cx: any, tab: any, layout: any, session: number): string?
	local root = layout.root
	local moved, why = cx.layout:move_to_new_tab(first(root), session, { focus = false })
	if not moved then
		return why or "?"
	end
	regrow(cx, root)
	copy_ratios(cx, moved, root, cx.session:layout(moved).root)
	if tab.name then
		cx.layout:name_tab(moved, tab.name)
	end
	if tab.color then
		cx.layout:color_tab(moved, tab.color)
	end
	-- Each arriving pane takes its tab's focus, and the tab is titled after the focused one.
	if layout.focus and not root.pane then
		cx.layout:focus(layout.focus)
	end
	return nil
end

local function leaves(node: any, into: { number }): { number }
	if node.pane then
		table.insert(into, node.pane)
	else
		leaves(node[1], into)
		leaves(node[2], into)
	end
	return into
end

-- Whether every tab of a session lies in `root` or in no project, with at least one in it: the shape of a
-- session an older version made for the project, which knew it only by name.
local function fits(cx: any, root: string, tabs: { any }): boolean
	local inside = false
	for _, tab in tabs do
		local layout = cx.session:layout(tab.id)
		if not layout then
			return false
		end
		for _, pane in leaves(layout.root, {}) do
			local info = cx.session:pane(pane)
			local at = info and projects.find(info.cwd)
			if at then
				if not projects.same(at, root) then
					return false
				end
				inside = true
			end
		end
	end
	return inside or #tabs == 0
end

-- Pairs a project with the session an older version made for it in this window, then known only by name, and
-- forgets a session that is gone. From here the session is remembered by id, so renaming it changes nothing.
local function claim(cx: any)
	local window = cx:window_key()
	local live: { [number]: boolean } = {}
	for _, s in cx.session:sessions() do
		live[s.id] = true
	end
	local owners: { [number]: boolean } = {}
	for _, project in projects.all() do
		local id = projects.session(project.root, window) or project.session
		if id and live[id] then
			projects.bind(project.root, window, id)
			owners[id] = true
		else
			projects.bind(project.root, window, nil)
		end
	end
	local tabs: { [number]: { any } } = {}
	for _, tab in cx.session:tabs() do
		local list = tabs[tab.session]
		if not list then
			list = {}
			tabs[tab.session] = list
		end
		table.insert(list :: { any }, tab)
	end
	for _, project in projects.all() do
		if not projects.session(project.root, window) then
			local name = string.lower(project.name)
			for _, s in cx.session:sessions() do
				if not owners[s.id] and string.lower(s.name) == name and fits(cx, project.root, tabs[s.id] or {}) then
					projects.bind(project.root, window, s.id)
					owners[s.id] = true
					break
				end
			end
		end
	end
end

-- The session a project uses: the one made for it, or a new one named after it; `created` when new and
-- still holding only the shell it opened with.
local function session_for(cx: any, root: string): (number, boolean)
	claim(cx)
	local window = cx:window_key()
	local id = projects.session(root, window)
	if id then
		return id, false
	end
	local name = projects.name(root)
	local taken: { [string]: boolean } = {}
	for _, s in cx.session:sessions() do
		taken[string.lower(s.name)] = true
	end
	local unique, n = name, 2
	while taken[string.lower(unique)] do
		unique, n = `{name} {n}`, n + 1
	end
	local made = cx.sessions:create({ name = unique, cwd = projects.native(root) })
	projects.bind(root, window, made.id)
	return made.id, true
end

local group = {
	session = session_for,
}

-- The project a tab should move to: its focused pane's, else its first pane's that has one. `home` is the
-- project of the session it is in, or "" for one with none. nil leaves the tab: it has no project, or a
-- pane in its session's own.
local function target(cx: any, layout: any, panes: { number }, home: string): string?
	local function root_of(pane: number): string?
		local info = cx.session:pane(pane)
		return info and projects.find(info.cwd)
	end
	local root = root_of(layout.focus)
	for _, pane in panes do
		local at = root_of(pane)
		if at then
			if home ~= "" and projects.same(at, home) then
				return nil
			end
			root = root or at
		end
	end
	return root
end

type Run = {
	only: { [number]: boolean }?, -- panes whose tabs may move; nil for every unlocked session
	left: { [number]: boolean }, -- sessions a tab was moved out of
	failed: { [number]: string }, -- tabs left behind, and why
	count: number,
}

local function wanted(run: Run, panes: { number }): boolean
	if not run.only then
		return true
	end
	for _, pane in panes do
		if run.only[pane] then
			return true
		end
	end
	return false
end

-- Moving a full window's tabs outlasts a handler's 500 ms budget, so each step moves one.
local function step(cx: any, run: Run)
	claim(cx)
	local window = cx:window_key()
	local live: { [number]: any } = {}
	local movable: { [number]: string } = {}
	local manual = run.only == nil
	for _, s in cx.session:sessions() do
		live[s.id] = s
		if not s.locked then
			local owner = projects.owner(s.id, window)
			if owner then
				movable[s.id] = owner.root
			elseif manual or s.name == STARTER then
				movable[s.id] = ""
			end
		end
	end

	local pick, pick_root, pick_name, pick_layout = nil :: any, "", "", nil :: any
	for _, tab in cx.session:tabs() do
		local home = movable[tab.session]
		local layout = home ~= nil and not run.failed[tab.id] and cx.session:layout(tab.id)
		if layout then
			local panes = leaves(layout.root, {})
			local root = if wanted(run, panes) then target(cx, layout, panes, home :: string) else nil
			if root then
				local dest = projects.session(root, window)
				local at = dest and live[dest]
				if #layout.floats > 0 then
					run.failed[tab.id] = t("group.floats")
				elseif not (at and at.locked) then
					local name = projects.name(root)
					if not pick or string.lower(name) < string.lower(pick_name) then
						pick, pick_root, pick_name, pick_layout = tab, root, name, layout
					end
				end
			end
		end
	end

	if pick then
		local shown = cx.session:focused()
		local session, created = session_for(cx, pick_root)
		local starter: number? = nil
		if created then
			-- A new session opens with a shell of its own.
			for _, tab in cx.session:tabs() do
				if tab.session == session then
					starter = tab.pane
				end
			end
		end
		local why = move_tab(cx, pick, pick_layout, session)
		if why then
			run.failed[pick.id] = why
		else
			run.left[pick.session] = true
			run.count += 1
		end
		if starter then
			cx.layout:close(starter)
		end
		-- Creating a session shows it; go back before a key can land there.
		if shown and cx.session:focused() ~= shown then
			cx.layout:focus(shown)
		end
		tern.timer(0, function(later)
			step(later, run)
		end)
		return
	end

	-- Closing a session ends its parked programs too, so any parked pane keeps them all.
	local parked = false
	for _, pane in cx.session:panes() do
		parked = parked or pane.parked == true
	end
	if not parked then
		local tabs: { [number]: boolean } = {}
		for _, tab in cx.session:tabs() do
			tabs[tab.session] = true
		end
		for _, s in cx.session:sessions() do
			-- A session made by hand is left where it is, empty or not.
			if run.left[s.id] and not tabs[s.id] and not s.locked and (s.name == STARTER or projects.owner(s.id, window)) then
				cx.sessions:close(s.id)
			end
		end
	end

	if run.only then
		return
	end
	local skipped, reason = 0, nil :: string?
	for _, why in run.failed do
		skipped += 1
		reason = why
	end
	if skipped > 0 then
		cx:toast("warning", t("group.skipped", { count = run.count, skipped = skipped }), reason)
	else
		cx:toast("success", t("group.moved", { count = run.count }))
	end
end

group.step = step

return group
