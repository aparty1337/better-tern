--!strict
-- Looks for a newer version on GitHub, once a day and when asked to, and installs it on request.
local process = require("./run")
local settings = require("./settings")
local t = require("./text")

local REPOSITORY = "aparty1337/better-tern"
local DAY = 24 * 60 * 60
local HOUR_MS = 60 * 60 * 1000

-- Shared by all windows and kept over reloads.
type Known = {
	checked: number?, -- when GitHub was last asked
	answered: number?, -- when it last answered
	latest: string?,
	told: string?, -- the version a toast already announced
	installing: string?, -- until a window loads with it
}

local update = {
	changed = (nil :: any) :: () -> (), -- the window's part
}

-- What goes on in this window, and whether its last check came to nothing.
local checking, installing, failed = false, false, false

local function known(): Known
	return tern.kv.get("update") or {}
end

local function note(name: string, value: any)
	local all: any = known()
	all[name] = value
	tern.kv.set("update", all)
end

local function own(): string
	return string.match(tern.fs.read(tern.plugin.dir .. "/plugin.toml"), '\nversion = "([^"]+)"') or ""
end
local OWN = own()

local function is_newer(a: string, b: string): boolean
	local left, right = string.gmatch(a, "%d+"), string.gmatch(b, "%d+")
	for _ = 1, 3 do
		local x, y = tonumber(left()) or 0, tonumber(right()) or 0
		if x ~= y then
			return x > y
		end
	end
	return false
end

-- The version there is to update to.
function update.version(): string?
	local latest = known().latest
	return if latest and is_newer(latest, OWN) then latest else nil
end

-- What the user asked for shows in the settings dialog, so a toast is for the daily check alone.
local function check(asked: boolean)
	if checking then
		return
	end
	checking, failed = true, false
	note("checked", os.time())
	update.changed()
	local url = `https://api.github.com/repos/{REPOSITORY}/releases/latest`
	tern.fetch(url, { timeout_ms = 20000 }, function(result, cx)
		local ok, release = pcall(tern.json.decode, result.body)
		local latest = result.status == 200 and ok and string.match(tostring(release.tag_name), "^v?(%d[%d%.]*)$")
		checking, failed = false, not latest
		if latest then
			note("latest", latest)
			note("answered", os.time())
		end
		update.changed()
		if latest and not asked and update.version() and known().told ~= latest then
			note("told", latest);
			(cx :: any):toast("info", t("update.out", { version = latest }), t("update.hint"))
		end
	end)
end

function update.watch()
	local checked = known().checked
	if settings.get("updates") and (not checked or os.time() - checked >= DAY) then
		check(false)
	end
	tern.timer(HOUR_MS, update.watch)
end

-- Tern loads the plugin anew once its files are replaced, so the new version reports the success.
function update.install(cx: any)
	local version = update.version()
	if not version or installing then
		return
	end
	installing = true
	note("installing", version)
	update.changed()
	cx:toast("info", t("update.running"))
	tern.fs.mkdir(tern.plugin.data)
	local argv = { "tern", "plugin", "install", "github.com/" .. REPOSITORY, "--force" }
	process.run(tern.plugin.data, argv, 300000, function(result, cx)
		if result.status ~= 0 then
			installing = false
			note("installing", nil)
			update.changed()
			cx:toast("error", t("update.failed"), process.reason(result))
		end
	end)
end

-- The settings dialog's row: how things stand, and a button for what can be done about it.
function update.row(): any
	local version, answered = update.version(), known().answered
	return {
		id = "version",
		label = "Better Tern " .. OWN,
		hint = if version
			then t("update.out", { version = version })
			elseif failed then t("update.unchecked")
			elseif answered then t("update.current", { when = tern.i18n.ago(answered, { form = "prose" }) })
			else nil,
		value = if installing
			then t("update.running")
			elseif checking then t("update.checking")
			elseif version then t("update.command", { version = version })
			else t("update.check"),
		off = installing or checking,
		main = version ~= nil,
	}
end

function update.press(cx: any)
	if update.version() then
		update.install(cx)
	else
		check(true)
	end
end

function update.report(cx: any)
	local wanted = known().installing
	if wanted and not is_newer(wanted, OWN) then
		note("installing", nil)
		cx:toast("success", t("update.done", { version = OWN }))
	end
end

return update
