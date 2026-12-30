-- Where Tern keeps both folders on an iPad, shown in the Files app as On My iPad › Tern
local DOCUMENTS = tern.plugin.dir .. "/../.."
local THEMES = DOCUMENTS .. "/Themes"
local PLUGINS = DOCUMENTS .. "/Plugins"

local TITLE = "iPad sync"
local RETRY_MS = 500
local MAX_ATTEMPTS = 20

local function write_changed(root, files)
	for path, text in files do
		assert(not string.find(path, "..", 1, true), `unsafe path {path}`)
		local target = `{root}/{path}`
		if tern.fs.exists(target) and tern.fs.read(target) == text then
			continue
		end
		tern.fs.mkdir((string.match(target, "^(.*)/")))
		tern.fs.write(target, text)
	end
end

-- Tern refuses settings that name a theme it has not noticed yet, so a new one takes a few attempts
local function apply(cx, settings, attempt, finish)
	local applied, reason = pcall(function()
		cx.settings:set_many(settings)
	end)
	if applied then
		finish(cx)
		return
	end
	if attempt == MAX_ATTEMPTS then
		cx:toast("error", TITLE, tostring(reason))
		return
	end
	tern.timer(RETRY_MS, function(later)
		apply(later, settings, attempt + 1, finish)
	end)
end

-- A Mac gets these files from chezmoi
local function is_available()
	return tern.runtime.os == "ios"
end

local function fetch(cx, receive)
	cx.hosts:send(nil, {}):next(function(answer, failure, later)
		if failure then
			later:toast("error", TITLE, tostring(failure))
			return
		end
		write_changed(THEMES, answer.themes)
		receive(later, answer, tern.json.decode(answer.settings))
	end)
end

tern.command({
	id = "sync",
	title = "Sync settings from host",
	available = is_available,
	run = function(cx)
		fetch(cx, function(later, answer, settings)
			apply(later, settings, 1, function(done)
				-- Last, as writing them reloads this plugin, which would drop the attempts left
				write_changed(PLUGINS, answer.plugins)
				done:toast("info", TITLE, "Settings, themes and plugins are up to date")
			end)
		end)
	end,
})

tern.command({
	id = "sync-theme",
	title = "Sync theme from host",
	available = is_available,
	run = function(cx)
		fetch(cx, function(later, _, settings)
			apply(later, { theme_dark = settings.theme_dark }, 1, function(done)
				done:toast("info", TITLE, "The theme is up to date")
			end)
		end)
	end,
})
