--!strict
local shade = require("shade")

local m: any = nil
local rows: { [string]: any } = {} -- by id

local function draw_row(ui: any, section: string, row: any)
	local id, control = row.id, row.id .. ":c"
	if not rows[id] then
		ui.el(id, section, "div")
		ui.classes(id, "row")
		ui.el(id .. ":t", id, "div")
		ui.classes(id .. ":t", "text")
		ui.el(id .. ":l", id .. ":t", "div")
		ui.el(id .. ":h", id .. ":t", "div")
		ui.el(control, id, if row.colors then "div" else "button")
		if row.colors then
			ui.classes(control, "colors")
			ui.attr(control, "role", "radiogroup")
			for n = 1, row.colors do
				local color = `{id}:{n}`
				ui.el(color, control, "button")
				ui.attr(color, "role", "radio")
				ui.attr(color, "aria-label", tostring(n))
				ui.bind(color, "click")
			end
		elseif row.on ~= nil then
			ui.attr(control, "role", "switch")
			ui.el(id .. ":k", control, "span")
			ui.classes(id .. ":k", "knob")
		else
			ui.classes(control, "choice")
			ui.el(id .. ":v", control, "span")
			ui.classes(id .. ":v", "value")
			if row.icon then
				ui.el(id .. ":i", control, "span")
				ui.classes(id .. ":i", "icon")
				ui.icon(id .. ":i", row.icon)
			end
		end
		if not row.colors then
			ui.bind(control, "click")
		end
	end
	rows[id] = row
	ui.text(id .. ":l", row.label)
	ui.text(id .. ":h", row.hint or "")
	ui.classes(id .. ":h", if row.hint then "hint" else "gone")
	ui.attr(control, "aria-label", row.label)
	if row.colors then
		for n = 1, row.colors do
			ui.attr(`{id}:{n}`, "aria-checked", tostring(tostring(n) == row.value))
		end
		return
	elseif row.on ~= nil then
		ui.classes(control, if row.on then "switch on" else "switch")
		ui.attr(control, "aria-checked", tostring(row.on))
		return
	end
	local value = row.value
	for _, option in row.options or {} do
		if option.id == row.value then
			value = option.label
		end
	end
	ui.text(id .. ":v", value)
	if not row.icon then
		-- The button's own words say what it does.
		ui.attr(control, "aria-label", value)
		ui.attr(control, "aria-disabled", tostring(row.off))
		ui.classes(control, if row.off then "choice plain off" elseif row.main then "choice plain main" else "choice plain")
	end
end

local function draw(ui: any, model: any)
	m = model
	ui.text("title", m.title)
	ui.attr("card", "aria-label", m.title)
	ui.attr("close", "title", m.close)
	-- The row about agy comes and goes with agy itself.
	local kept: { [string]: boolean } = {}
	for _, section in m.sections do
		for _, row in section.rows do
			kept[row.id] = true
		end
	end
	for id in rows do
		if not kept[id] then
			ui.remove(id)
			rows[id] = nil
		end
	end
	for _, section in m.sections do
		ui.text(section.id .. ":t", section.title)
		for i, row in section.rows do
			local new = not rows[row.id]
			draw_row(ui, section.id, row)
			local after = section.rows[i + 1]
			if new and after and rows[after.id] then
				ui.insert(row.id, section.id, after.id)
			end
		end
	end
end

return {
	mount = function(ui: any, model: any)
		ui.el("scrim", "", "div")
		ui.classes("scrim", "scrim")
		ui.el("card", "scrim", "div")
		ui.classes("card", "card")
		ui.attr("card", "role", "dialog")
		ui.attr("card", "tabindex", "-1")
		ui.el("head", "card", "div")
		ui.classes("head", "head")
		ui.el("title", "head", "div")
		ui.classes("title", "title")
		ui.el("close", "head", "button")
		ui.classes("close", "close")
		ui.icon("close", "x")
		ui.el("body", "card", "div")
		ui.classes("body", "body")
		for _, section in model.sections do
			ui.el(section.id .. ":t", "body", "div")
			ui.classes(section.id .. ":t", "group")
			ui.el(section.id, "body", "div")
			ui.classes(section.id, "rows")
		end
		shade.bind(ui)
		ui.bind("close", "click")
		draw(ui, model)
		ui.layer("scrim", "modal", { trap = "modal", focus = "card" })
	end,
	update = draw,
	event = function(ui: any, ev: any)
		local row = rows[string.match(ev.key, "^(.+):c$") or ""]
		local colored, color = string.match(ev.key, "^(.+):(%d+)$")
		if ev.ev == "menu" then
			if row and ev.value ~= "" then
				ui.send(row.id, "choose", ev.value)
			end
		elseif shade.clicked(ev) then
			ui.send("card", "close", "")
		elseif ev.ev ~= "click" then
			return
		elseif ev.key == "close" then
			ui.send("card", "close", "")
		elseif color then
			ui.send(colored, "choose", color)
		elseif row and row.on ~= nil then
			ui.send(row.id, "switch", tostring(not row.on))
		elseif row and row.options then
			ui.menu(ev.key, row.options, { select = row.value })
		elseif row and not row.off then
			ui.send(row.id, "ask", "")
		end
	end,
}
