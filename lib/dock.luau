--!strict
-- The Git tab's button, the changed lines and the commit button in Tern's widget bar or toolbar, the latter's
-- menu, and the card beside it where a message is written.
local commit = require("./commit")
local desk = require("./desk")
local form = require("./form")
local play = require("./play")
local projects = require("./projects")
local repo = require("./repo")
local settings = require("./settings")
local t = require("./text")
local update = require("./update")
local writer = require("./writer")

local DOCK = "dock"
local MOST_FILES = 100 -- in the card's list; the rest is only counted

-- In Tiles with the tabs at the side Tern's toolbar has room before its icons, unless the window is narrow. The
-- dock then leaves the widget bar for it (`styles/place.css`), if the user didn't put the Git widget there. Tern
-- knows no `min-width` in a media query, so a narrow window makes `--bt-wide` invalid, and with it all that names it.
local TOOLBAR = [[
html { --bt-wide: ; }
@media (max-width: 1200px) { html { --bt-wide: initial; } }
html.lay-tiles.tabs-v:not(:has(#widgetbar.editing, #widgetbar .wg[data-widget='better-tern/git'])) {
	--bt-tb-stand: var(--bt-wide) fixed;
	--bt-tb-show: var(--bt-wide) block;
	--bt-tb-size: var(--bt-wide) 28px;
	--bt-tb-spot: var(--bt-wide) 480px;
	--bt-tb-back: var(--bt-wide) 0px;
	--bt-tb-top: var(--bt-wide) calc((var(--tn-bar) / var(--tn-zoom, 1) - 28px) / 2 + var(--bt-gap, 0px));
	--bt-tb-right: var(--bt-wide) calc(244px + var(--bt-tool, 0px) + var(--bt-caption, 12px));
	--bt-tb-under: var(--bt-wide) 0px;
	--bt-tb-clip: var(--bt-wide) visible;
	--bt-tb-room: var(--bt-wide) 520px;
	--bt-tb-strip: var(--bt-wide) 0px;
	--bt-tb-foot: var(--bt-wide) var(--tn-card-in);
	/* The window's own minimize, maximize and close buttons. */
	&.csd { --bt-caption: calc(112px / var(--tn-zoom, 1)); }
	/* The Agent Inspector's button comes and goes among the icons. */
	&:has(#tabbar .tn-insp-t.offered) { --bt-tool: 30px; }
	/* Words as wide as their language makes them, about an update or a chat on its way to the cloud, stand among the
	   icons too: they go to the row's start, and give way when it gets tight. */
	#tabbar .tb-in > :is(.tb-tools, .tn-ib-badge) { order: 2; }
	#tabbar .tb-in > .tb-sp { order: 1; min-width: var(--bt-tb-room, 8px); }
	#tabbar .tb-in > :is(.tn-up, .tn-kick) { flex: 0 1 auto; min-width: 31px; margin-left: 6px; }
	#tabbar .tb-in > :is(.tn-up, .tn-kick) > .lbl { min-width: 0; overflow: hidden; text-overflow: ellipsis; }
	/* Without a widget in it the bar takes no room. */
	&.tn-widgets:not(:has(#widgetbar .wg)) {
		--bt-strip: var(--bt-tb-strip, calc(26px * var(--tn-zoom, 1) + var(--tn-wg-lift, 0px)));
		.tn-stage { bottom: calc(var(--bt-strip) + var(--tn-inset) - var(--tn-card-in)); }
		&:not(.ft-over) .tn-stage > .ft { bottom: var(--bt-tb-foot, calc(var(--tn-card-in) - var(--bt-strip) - var(--tn-inset))); }
	}
}
]]

local dock = {
	settings = (nil :: any) :: (cx: any) -> (), -- opens the settings; the window's part
}

local at_work = false -- whether the button has something to do
local card_on: commit.Draft? = nil
-- Its mount. Every card gets one of its own: put in the place of another, it would show the text typed there.
local card, cards = "", 0

-- How many new commits the server has. After a rebase here, those it has are the branch's own old ones.
local function news(r: repo.Repo): number
	return if commit.is_rewritten(r) then 0 else r.behind
end

-- What the button does now. A pull request is never it.
local function leading(r: repo.Repo): string
	return if r.files > 0 then "commit" elseif news(r) > 0 then "pull" elseif r.ahead > 0 then "push" else ""
end

local function pull_label(r: repo.Repo): string
	return t("dock.pull") .. (if news(r) > 0 then ` ↓{tern.i18n.number(news(r))}` else "")
end

local function push_label(r: repo.Repo): string
	return `{t(if commit.is_rewritten(r) then "desk.force_push" else "dock.push")} ↑{tern.i18n.number(r.ahead)}`
end

local function menu(r: repo.Repo): { any }
	local rows: { any } = {}
	if r.files > 0 then
		table.insert(rows, { id = "commit_push", label = t("dock.commit_push") })
		table.insert(rows, { id = "commit", label = t("dock.commit_only") })
	end
	if r.ahead > 0 then
		table.insert(rows, { id = "push", label = push_label(r) })
	end
	if r.upstream and not r.operation then
		table.insert(rows, { id = "pull", label = pull_label(r) })
	end
	if repo.has_own_commit(r) and not r.operation then
		table.insert(rows, { id = "undo", label = t("dock.undo") })
	end
	if repo.base(r) then
		table.insert(rows, "-")
		table.insert(rows, { id = "pr", label = t("dock.pr") .. "…" })
	end
	table.insert(rows, "-")
	table.insert(rows, { id = "settings", label = t("settings.title") .. "…" })
	local version = update.version()
	if version then
		table.insert(rows, { id = "update", label = t("update.command", { version = version }) })
	end
	return rows
end

local function press(cx: any)
	local r = repo.shown
	local what = r and leading(r)
	if what == "commit" then
		commit.start(cx, settings.get("push"))
	elseif what == "pull" then
		commit.pull(cx)
	elseif what == "push" then
		commit.push(cx)
	elseif r then
		commit.submit(r.root, cx)
	end
end
dock.press = press

local function choose(id: string, cx: any)
	if id == "commit_push" or id == "commit" then
		commit.start(cx, id == "commit_push")
	elseif id == "push" then
		commit.push(cx)
	elseif id == "pull" then
		commit.pull(cx)
	elseif id == "undo" then
		commit.undo(cx)
	elseif id == "pr" then
		commit.pull_request(cx)
	elseif id == "settings" then
		dock.settings(cx)
	elseif id == "update" then
		update.install(cx)
	end
end

-- The part beside the Git tab's button; nil without anything to do.
local function work_model(r: repo.Repo, draft: commit.Draft?): any
	local running = commit.busy[r.root]
	if not running and draft and draft.writing then
		running = { key = "dock.writing", args = { name = draft.by.name } }
	end
	local what = leading(r)
	if what == "" and not running and not draft then
		return nil
	end
	return {
		added = "+" .. tern.i18n.number(r.added),
		removed = "−" .. tern.i18n.number(r.removed),
		dirty = r.files > 0,
		changes = t("dock.changes"),
		behind = if news(r) > 0 and what ~= "pull" then tern.i18n.number(news(r)) else nil,
		behind_hint = t("dock.behind", { count = news(r) }),
		action = if running
			then t(running.key, running.args)
			elseif what == "pull" then pull_label(r)
			elseif what == "push" then push_label(r)
			elseif what == "" then t("dock.pr")
			else form.action(settings.get("push")),
		-- The other labels bring an arrow with their count.
		arrow = what == "commit",
		busy = running ~= nil,
		hint = if r.branch then t("dock.branch", { name = r.branch }) else t("dock.detached"),
		more = t("dock.more"),
		menu = menu(r),
	}
end

local function dock_event(ev: any, cx: any)
	if ev.ev == "git" then
		desk.open(cx)
	elseif ev.ev == "changes" then
		cx:command("review_changes")
	elseif ev.ev == "play" then
		local r = repo.shown
		if r then
			play.run(cx, r.root)
		end
	elseif ev.ev == "playmenu" then
		local r = repo.shown
		if r then
			play.menu(cx, r.root)
		end
	elseif ev.ev == "press" then
		press(cx)
	elseif ev.ev == "choose" then
		choose(ev.value, cx)
	end
end

-- A widget of Tern's own bar draws one icon and one text, so this one only holds the place, which the user
-- picks in the bar's editor; outside of the editor the dock itself stands there (`styles/place.css`).
function dock.offer()
	tern.css("toolbar", if settings.get("toolbar") then TOOLBAR else "")
	tern.chrome.widget("git", {
		name = "Git",
		description = t("desk.command"),
		icon = "branch",
		render = function()
			local r = repo.shown
			local work = r and work_model(r, nil)
			return { text = if work then work.action else "" }
		end,
	})
end

local function draw_dock(r: repo.Repo?, draft: commit.Draft?)
	local model = {
		git = t("desk.command"),
		work = r and work_model(r, draft),
		play = if r then play.model(r.root) else nil,
	}
	at_work = model.work ~= nil
	-- Whether it is mounted is Tern's to say: a handler cut off for running too long may never have got there.
	-- In this slot Escape passes it by, for the review or another block shown over the tab.
	if not pcall(tern.ui.update, DOCK, model) then
		tern.ui.mount(DOCK, { ui = "dock", slot = "statusbar.widget", model = model, event = dock_event })
	end
end

local function card_model(d: commit.Draft): any
	local r = d.repo
	local model = form.model(d)
	model.project = projects.base(r.root)
	model.branch = r.branch :: string .. (if d.base then ` → {d.base}` else "")
	model.request = d.kind == "pr"
	model.list = if commit.can_pick(d) then form.files(d, MOST_FILES) else nil
	model.files = if model.request
		then ""
		else t("dock.files", { count = if model.list then model.list.count else tern.i18n.number(r.files) })
	model.fresh = d.fresh
	model.close = t("add.close")
	return model
end

local function draw_card(draft: commit.Draft?)
	if draft == card_on and (not draft or pcall(tern.ui.update, card, card_model(draft))) then
		return
	end
	tern.ui.unmount(card)
	card_on = draft
	if not draft then
		return
	end
	cards += 1
	card = "commit-" .. cards
	tern.ui.mount(card, {
		ui = "commit",
		slot = "statusbar.widget",
		model = card_model(draft),
		event = function(ev, cx)
			if ev.ev == "subject" then
				draft.subject = ev.value
			elseif ev.ev == "body" then
				draft.body = ev.value
			elseif ev.ev == "tick" or ev.ev == "untick" then
				commit.tick(draft.repo.root, if ev.value ~= "" then ev.value else nil, ev.ev == "tick")
			elseif ev.ev == "rewrite" then
				commit.rewrite(draft.repo.root, writer.named(ev.value))
			elseif ev.ev == "stop" then
				commit.stop(draft.repo.root)
			elseif ev.ev == "submit" then
				commit.submit(draft.repo.root, cx)
			elseif ev.ev == "close" then
				commit.close(draft.repo.root)
			end
		end,
		closed = function(reason)
			if reason == "dismissed" then
				commit.close(draft.repo.root)
			end
		end,
	})
	-- Coming back to this repository later must not take the keys from the terminal.
	draft.fresh = false
end

function dock.draw()
	local r = repo.shown
	local draft = r and not commit.busy[r.root] and commit.drafts[r.root] or nil
	if r and r.branch and draft and draft.kind == "commit" then
		draft.repo = r -- its files as git last told them
	end
	draw_dock(r, draft)
	tern.chrome.refresh()
	draw_card(if draft and not draft.quiet and not desk.shown then draft else nil)
end

function dock.is_shown(): boolean
	return at_work
end

return dock
