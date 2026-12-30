local KEYS = {
	j = "line-down",
	down = "line-down",
	["ctrl+e"] = "line-down",
	["ctrl+j"] = "line-down",
	k = "line-up",
	up = "line-up",
	["ctrl+y"] = "line-up",
	["ctrl+k"] = "line-up",
	["ctrl+d"] = "half-page-down",
	["ctrl+u"] = "half-page-up",
	["ctrl+f"] = "page-down",
	pagedown = "page-down",
	["ctrl+b"] = "page-up",
	pageup = "page-up",
	g = "top",
	["shift+g"] = "bottom",
	q = "quit",
	escape = "quit",
	["ctrl+bracket_left"] = "quit",
	["ctrl+c"] = "quit",
}

return {
	mount = function(ui)
		ui.el("scroll", "", "div")
		ui.classes("scroll", "scroll")
		ui.text("scroll", "SCROLL")
		ui.attr("scroll", "tabindex", "0")
		for chord, action in KEYS do
			ui.shortcut("scroll", chord, action)
		end
		-- The terminal gives up the focus only once this is shown, after mount returns
		ui.after(0, function(later)
			later.focus("scroll")
		end)
	end,
	event = function(ui, event)
		if event.ev == "shortcut" then
			ui.send("scroll", event.value, "")
		end
	end,
}
