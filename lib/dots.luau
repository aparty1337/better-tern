--!strict
-- A dot in the color of its project beside every session the plugin made, to find it at a glance.
local projects = require("./projects")
local settings = require("./settings")

-- Tern tells nobody that sessions traded places or got another name, so they are looked at this often.
local LOOK_MS = 400

-- Every heading has a dot, though one of no width without a project, and is slow to change it: a session that
-- moves takes its own along, and the next look has come before it would get that of its new place. Under a filter
-- some headings are missing, so none has one.
local HEADINGS = [[
#sidebar .tn-vt .nav-head::before {
	content: "";
	flex: none;
	width: 0;
	height: 8px;
	margin-right: -6px;
	border-radius: 50%;
	transition: background-color 0s 0.8s, width 0s 0.8s, margin-right 0s 0.8s;
}
#sidebar:has(.tn-vt-find .has-text) .nav-head::before { display: none; }
]]
-- The toolbar's button has an icon, whose place the dot takes.
local BUTTON = "box-sizing: border-box; border: 2px solid transparent; border-radius: 50%; color: transparent;"

local dots = {
	root = nil :: string?, -- the project of the session shown, if it has one
}

local drawn = ""
local looking: any = nil

-- The sessions in the order the side panel lists them: by machine, then as the user put them.
local function listed(cx: any): { any }
	local list, hosts = cx.sessions:list(), cx.hosts:list()
	if #hosts > 1 then
		local machine: { [number]: number }, place: { [number]: number } = {}, {}
		for i, host in hosts do
			machine[host.id] = i
		end
		for i, s in list do
			place[s.id] = i
		end
		table.sort(list, function(a, b)
			local x, y = machine[a.host] or math.huge, machine[b.host] or math.huge
			return if x == y then place[a.id] < place[b.id] else x < y
		end)
	end
	return list
end

local function quoted(text: string): string
	return '"' .. string.gsub(string.gsub(text, '["\\]', "\\%0"), "%c", "\\FFFD ") .. '"'
end

-- Nothing in the window names the session of a heading in the side panel, so that goes by its place. The button
-- in the toolbar has the session's name, which says nothing when two have the same.
local function sheet(cx: any): string
	local list, window = listed(cx), cx:window_key()
	local named: { [string]: number }, roots: { [number]: string }, open: { string } = {}, {}, {}
	dots.root = nil
	for i, s in list do
		named[s.name] = (named[s.name] or 0) + 1
		local project = projects.owner(s.id, window)
		if project then
			roots[i] = project.root
			table.insert(open, project.root)
			if s.current then
				dots.root = project.root
			end
		end
	end
	local rules = { HEADINGS }
	for i, s in list do
		local root = roots[i]
		if root then
			local color = `var(--bt-dot-{projects.color(root, open)})`
			table.insert(rules, `#sidebar .tn-vt > .nav-group:nth-child({i} of .nav-group) > .nav-head::before \{ width: 8px; margin-right: 0; background-color: {color}; }`)
			if named[s.name] == 1 then
				table.insert(rules, `#tn-session-tab[aria-label={quoted(s.name)}] .ico \{ {BUTTON} background: {color} padding-box; }`)
			end
		end
	end
	return table.concat(rules, "\n")
end

local function look(cx: any)
	looking = nil
	dots.draw(cx)
end

-- `at_once` for a color the user just chose, which isn't slow to change.
function dots.draw(cx: any, at_once: boolean?)
	local on = settings.get("dots")
	local now = if on then sheet(cx) else ""
	if at_once then
		now = string.gsub(now, "transition: [^;]+;", "", 1)
	end
	if now ~= drawn then
		drawn = now
		tern.css("dots", now)
	end
	if on and not looking then
		looking = tern.timer(LOOK_MS, look)
	end
end

return dots
