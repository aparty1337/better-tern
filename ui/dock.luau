--!strict
local function line(path: string): string
	return `<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><path d="{path}"/></svg>`
end
local GIT = line("M5 4.8v6.4M5 8.6h3.6c1.3 0 2.4-1 2.4-2.4v-.6M5 4.8a1.4 1.4 0 1 0 0-2.8 1.4 1.4 0 0 0 0 2.8M5 14a1.4 1.4 0 1 0 0-2.8A1.4 1.4 0 0 0 5 14M11 5.6a1.4 1.4 0 1 0 0-2.8 1.4 1.4 0 0 0 0 2.8")
local DIFF = line("M3.5 2.5h6l3 3v8h-9zM8 5.8v3.4M6.3 7.5h3.4M6.3 11.3h3.4")
local UP = line("M8 13V3.5M4.5 7 8 3.5 11.5 7")
local DOWN = line("M8 3v9.5M4.5 9 8 12.5 11.5 9")
local MORE = line("M5 6.5 8 9.5 11 6.5")
local PLAY = line("M5.5 3.5v9l7-4.5z")
local CHECK = line("M3.5 8.5l3 3 6-7")
local CROSS = line("M4.5 4.5l7 7M11.5 4.5l-7 7")

type Work = {
	added: string, removed: string, dirty: boolean, changes: string, behind: string?, behind_hint: string,
	action: string, arrow: boolean, busy: boolean, hint: string, more: string, menu: { any },
}

type Play = { label: string, title: string, state: string, steady: boolean? }

type Model = { git: string, work: Work?, play: Play?, row: boolean }

local m: Work = nil :: any
local p: Play = nil :: any

local function draw(ui: any, model: Model)
	ui.classes("dock", if model.work then "gd-dock" else "gd-dock idle")
	p = model.play
	ui.classes("play", if p then "part play" else "part play gone")
	ui.attr("play", "title", if p then p.title else "")
	ui.classes("playmore", if p then "part playmore" else "part playmore gone")
	ui.attr("playmore", "title", if p then p.title else "")
	ui.text("playlabel", if p then p.label else "")
	local state = if p then p.state else ""
	ui.classes("playicon", if state == "running" then "gone" else "icon")
	ui.classes("playspin", if state ~= "running" then "gone" elseif p.steady then "steady" else "spin")
	ui.classes("playmark", if state == "done" then "icon added" elseif state == "failed" then "icon removed" else "gone")
	ui.svg("playmark", if state == "failed" then CROSS else CHECK)
	ui.attr("play", "aria-busy", tostring(state == "running"))
	ui.classes("runrule", if p then "rule" else "rule gone")
	ui.attr("git", "title", model.git)
	ui.classes("git", "part git")
	if not model.work then
		return
	end
	m = model.work
	ui.classes("changes", if m.dirty then "part" else "part gone")
	ui.classes("rule", if m.dirty then "rule" else "rule gone")
	ui.attr("changes", "title", m.changes)
	ui.text("added", m.added)
	ui.text("removed", m.removed)
	ui.classes("behind", if m.behind then "part behind" else "part gone")
	ui.classes("rule2", if m.behind then "rule" else "rule gone")
	ui.attr("behind", "title", m.behind_hint)
	ui.text("count", m.behind or "")
	ui.text("label", m.action)
	ui.attr("commit", "title", m.hint)
	ui.classes("commit", if m.busy then "part busy" else "part")
	ui.attr("commit", "aria-disabled", tostring(m.busy))
	ui.attr("commit", "aria-busy", tostring(m.busy))
	ui.classes("arrow", if m.arrow and not m.busy then "icon" else "gone")
	ui.classes("spin", if m.busy then "spin" else "gone")
	ui.classes("more", if m.busy then "part more gone" else "part more")
	ui.attr("more", "title", m.more)
end

return {
	mount = function(ui: any, model: Model)
		ui.el("dock", "", "div")
		-- Not button elements: a press would take the keys from the terminal.
		ui.el("play", "dock", "div")
		ui.attr("play", "role", "button")
		ui.bind("play", "click")
		ui.bind("play", "contextmenu")
		ui.el("playicon", "play", "span")
		ui.svg("playicon", PLAY)
		ui.el("playspin", "play", "span")
		ui.el("playlabel", "play", "span")
		ui.classes("playlabel", "playlabel")
		ui.el("playmark", "play", "span")
		ui.el("playmore", "dock", "div")
		ui.attr("playmore", "role", "button")
		ui.bind("playmore", "click")
		ui.bind("playmore", "contextmenu")
		ui.el("playchev", "playmore", "span")
		ui.classes("playchev", "icon")
		ui.svg("playchev", MORE)
		ui.el("runrule", "dock", "span")
		ui.classes("runrule", "rule")
		for _, key in { "git", "changes", "behind", "commit", "more" } do
			if key == "changes" then
				ui.el("rule0", "dock", "span")
				ui.classes("rule0", "rule")
			elseif key == "behind" then
				ui.el("rule", "dock", "span")
			elseif key == "commit" then
				ui.el("rule2", "dock", "span")
			end
			ui.el(key, "dock", "div")
			ui.attr(key, "role", "button")
			ui.bind(key, "click")
		end
		ui.el("tree", "git", "span")
		ui.classes("tree", "icon")
		ui.svg("tree", GIT)
		ui.el("diff", "changes", "span")
		ui.classes("diff", "icon")
		ui.svg("diff", DIFF)
		ui.el("added", "changes", "span")
		ui.classes("added", "added")
		ui.el("removed", "changes", "span")
		ui.classes("removed", "removed")
		ui.el("down", "behind", "span")
		ui.classes("down", "icon")
		ui.svg("down", DOWN)
		ui.el("count", "behind", "span")
		ui.el("arrow", "commit", "span")
		ui.svg("arrow", UP)
		ui.el("spin", "commit", "span")
		ui.el("label", "commit", "span")
		ui.attr("more", "aria-haspopup", "menu")
		ui.el("chevron", "more", "span")
		ui.classes("chevron", "icon")
		ui.svg("chevron", MORE)
		draw(ui, model)
		if model.row then
			ui.layer("dock", "tooltip", { trap = "none" })
		end
	end,
	update = draw,
	event = function(ui: any, ev: any)
		if ev.ev == "menu" then
			if ev.value ~= "" then
				ui.send("dock", "choose", ev.value)
			end
		elseif ev.ev == "contextmenu" then
			if (ev.key == "play" or ev.key == "playmore") and p then
				ui.send("dock", "playmenu", "")
			end
		elseif ev.ev ~= "click" then
			return
		elseif ev.key == "git" or ev.key == "changes" then
			ui.send("dock", ev.key, "")
		elseif ev.key == "play" then
			if p then
				ui.send("dock", "play", "")
			end
		elseif ev.key == "playmore" then
			if p then
				ui.send("dock", "playmenu", "")
			end
		elseif m.busy then
			return
		elseif ev.key == "more" then
			ui.menu("more", m.menu)
		elseif ev.key == "behind" then
			ui.send("dock", "choose", "pull")
		elseif ev.key == "commit" then
			ui.send("dock", "press", "")
		end
	end,
}
