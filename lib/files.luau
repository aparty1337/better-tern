--!strict
-- Tern's Files pane on the right of the blocks. Tern keeps it on the left and has no setting for the
-- side, so this leans on the classes of its window: `.ft` is the pane, `.tn-stage` holds the blocks, and
-- `ft-over` is set while a narrow window lays the pane over them. The Agent Inspector (`.tn-inspector`) stands
-- there too, in the blocks' right margin; it goes beyond the pane. Where the pane reaches down beside the widget
-- bar, the bar makes room on its side.
local settings = require("./settings")

local WIDTH = "file_tree.width"
local INSPECTOR = "inspector_width"
local GRIP = "grip"

-- Tern gives the pane at most 45% of the window. Its own border is hidden, as a drag there goes the
-- wrong way; `ui/grip.luau` takes its place.
local SHEET = [[
html:has(.tn-stage > .ft.on) { --bt-files: min(WIDTH, 45vw); }
html:not(.ft-over) .tn-stage:has(> .ft.on) {
	margin-left: 0 !important;
	right: calc(var(--tn-inset, 0px) - var(--tn-card-in, 0px) + var(--bt-files)) !important;
	> :is(.tn-inspector, .tn-insp-grip) { left: calc(100% + var(--bt-files)) !important; }
}
.tn-stage > .ft { left: auto !important; right: calc(-1 * var(--bt-files)) !important; width: var(--bt-files) !important; }
html.ft-over .tn-stage > .ft { right: 0 !important; }
.tn-stage > .ft > .ft-grip { display: none !important; }
html.tn-widgets:is(.dense-islands, .lay-tiles):not(.lay-dock, .ft-over) #widgetbar {
	margin-left: 0 !important;
	margin-right: calc(var(--bt-files, 0px) / var(--tn-zoom, 1)) !important;
}
]]

local files = {}
local drawn = ""
local grip_on = false
local dragged: number? = nil -- the width while the border is held; Tern learns it on release

local function show_grip()
	tern.ui.mount(GRIP, {
		ui = "grip",
		slot = "overlay.panel",
		event = function(ev, cx)
			local rule = cx.settings:describe(WIDTH)
			if ev.ev == "width" then
				dragged = math.clamp(tonumber(ev.value) :: number, rule.range.min, rule.range.max)
			elseif ev.ev == "reset" then
				cx.settings:set(WIDTH, rule.default)
			else
				if ev.ev == "done" and dragged then
					cx.settings:set(WIDTH, dragged)
				end
				dragged = nil
			end
			files.draw(cx)
		end,
		-- Escape took it; the next draw brings it back.
		closed = function()
			grip_on = false
		end,
	})
	grip_on = true
end

-- Tern doesn't say when a width changes, so this runs again whenever something happens in the window.
function files.draw(cx: any)
	local on = settings.get("files_right")
	local width = dragged or cx.settings:get(WIDTH)
	-- What the inspector takes, for what `styles/place.css` puts beside it.
	local sheet = `html:has(.tn-stage > .tn-inspector.on) \{ --bt-inspector: {cx.settings:get(INSPECTOR)}px; }\n`
		.. (if on then (string.gsub(SHEET, "WIDTH", `{width}px`)) else "")
	if sheet ~= drawn then
		drawn = sheet
		tern.css("files", sheet)
	end
	if on and not grip_on then
		show_grip()
	elseif grip_on and not on then
		grip_on = false
		tern.ui.unmount(GRIP)
	end
end

return files
