local LIST_KEYS = {
	["ctrl+j"] = "next",
	["ctrl+n"] = "next",
	down = "next",
	["ctrl+k"] = "previous",
	["ctrl+p"] = "previous",
	up = "previous",
	enter = "choose",
	escape = "cancel",
	["ctrl+bracket_left"] = "cancel",
}

local tabs = {}
local matches = {}
local selected = 1

local function row_key(index)
	return "row" .. index
end

local function add(ui, key, parent, tag, class, text)
	ui.el(key, parent, tag)
	ui.classes(key, class)
	if text then
		ui.text(key, text)
	end
end

local function add_key_hint(ui, key, cap, meaning)
	add(ui, key, "foot", "span", "hint")
	add(ui, key .. "cap", key, "span", "kbd", cap)
	add(ui, key .. "meaning", key, "span", "meaning", meaning)
end

local function select_row(ui, index)
	if #matches == 0 then
		return
	end
	if matches[selected] then
		ui.attr(row_key(selected), "aria-selected", "false")
	end
	selected = (index - 1) % #matches + 1
	ui.attr(row_key(selected), "aria-selected", "true")
	ui.scroll_into_view(row_key(selected), "nearest")
end

local function show_matches(ui, query)
	for index in matches do
		ui.remove(row_key(index))
	end
	matches = {}
	local wanted = string.lower(query)
	for _, tab in tabs do
		if string.find(string.lower(tab.label), wanted, 1, true) then
			table.insert(matches, tab)
			local key = row_key(#matches)
			add(ui, key, "list", "div", "ck-item")
			add(ui, key .. "icon", key, "span", "ck-ic")
			ui.icon(key .. "icon", "terminal")
			add(ui, key .. "label", key, "span", "ck-label", tab.label)
			if tab.current then
				add(ui, key .. "check", key, "span", "check")
				ui.attr(key .. "check", "aria-label", "Current")
				ui.icon(key .. "check", "check")
			end
			ui.bind(key, "click")
		end
	end
	selected = 1
	select_row(ui, 1)
end

local function choose(ui, index)
	local tab = matches[index]
	if tab then
		ui.send("tabs", "choose", tostring(tab.pane))
	end
end

return {
	mount = function(ui, model)
		tabs = model.tabs
		add(ui, "tabs", "", "div", "cmdk tabs")
		add(ui, "top", "tabs", "div", "ck-top")
		add(ui, "icon", "top", "span", "icon")
		ui.icon("icon", "terminal")
		ui.el("query", "top", "input")
		ui.attr("query", "placeholder", "Go to tab")
		ui.attr("query", "aria-label", "Go to tab")
		ui.bind("query", "input")
		add(ui, "escape", "top", "span", "kbd", "esc")
		add(ui, "list", "tabs", "div", "ck-list")
		add(ui, "foot", "tabs", "div", "ck-foot")
		add_key_hint(ui, "enter", "↵", "go to tab")
		add_key_hint(ui, "cancel", "esc", "cancel")
		for chord, action in LIST_KEYS do
			ui.shortcut("tabs", chord, action)
		end
		show_matches(ui, "")
		select_row(ui, model.current)
		-- The terminal gives up the focus only once this list is shown, after mount returns
		ui.after(0, function(later)
			later.focus("query")
		end)
	end,
	event = function(ui, event)
		if event.ev == "input" then
			show_matches(ui, event.value)
			return
		end
		if event.ev == "click" then
			choose(ui, tonumber(string.match(event.key, "%d+")))
			return
		end
		if event.value == "next" then
			select_row(ui, selected + 1)
			return
		end
		if event.value == "previous" then
			select_row(ui, selected - 1)
			return
		end
		if event.value == "choose" then
			choose(ui, selected)
			return
		end
		ui.send("tabs", "cancel", "")
	end,
}
