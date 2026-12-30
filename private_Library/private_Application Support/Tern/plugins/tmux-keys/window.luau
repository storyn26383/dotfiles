local RIGHT = "right"
local DOWN = "down"
local KEEP_FOCUS = { focus = false }

local function leaf(pane)
	return { pane = pane }
end

local function split(direction, first, second)
	return { split = direction, first, second }
end

local function slice(panes, from, to)
	return table.move(panes, from, to, 1, {})
end

local function chain(panes, direction)
	local node = leaf(panes[#panes])
	for index = #panes - 1, 1, -1 do
		node = split(direction, leaf(panes[index]), node)
	end
	return node
end

local function side_by_side(panes)
	return chain(panes, RIGHT)
end

local function stacked(panes)
	return chain(panes, DOWN)
end

local function main_on_top(panes)
	return split(DOWN, leaf(panes[1]), side_by_side(slice(panes, 2, #panes)))
end

local function main_on_left(panes)
	return split(RIGHT, leaf(panes[1]), stacked(slice(panes, 2, #panes)))
end

local function grid(panes)
	return split(DOWN, side_by_side(slice(panes, 1, 2)), side_by_side(slice(panes, 3, 4)))
end

local LAYOUT_CYCLES = {
	[2] = { side_by_side, stacked },
	[3] = { main_on_top, main_on_left },
	[4] = { main_on_top, main_on_left, grid },
}

local function leaves(node, found)
	found = found or {}
	if node.pane then
		table.insert(found, node.pane)
		return found
	end
	leaves(node[1], found)
	return leaves(node[2], found)
end

-- Ratios are ignored, so a resized layout is still recognised
local function same_structure(left, right)
	if left.pane or right.pane then
		return left.pane ~= nil and right.pane ~= nil
	end
	return left.split == right.split
		and same_structure(left[1], right[1])
		and same_structure(left[2], right[2])
end

local function next_layout(root, panes)
	local cycle = LAYOUT_CYCLES[#panes]
	if not cycle then
		return nil
	end
	for index, build in cycle do
		if same_structure(root, build(panes)) then
			return cycle[index % #cycle + 1](panes)
		end
	end
	return cycle[1](panes)
end

-- Every pane but the first moves exactly once, next to one already in place, so the old splits
-- collapse on the way and only the new tree is left.
local function rebuild(cx, node)
	if node.pane then
		return
	end
	cx.layout:move(leaves(node[2])[1], leaves(node[1])[1], node.split, KEEP_FOCUS)
	rebuild(cx, node[1])
	rebuild(cx, node[2])
end

local function focused_tab(cx)
	local pane = cx.session:focused()
	return pane and cx.session:tab_of(pane)
end

local function focused_layout(cx)
	local tab = focused_tab(cx)
	return tab and cx.session:layout(tab)
end

tern.command({
	id = "next-layout",
	title = "Next pane layout",
	run = function(cx)
		local layout = focused_layout(cx)
		if not layout then
			return
		end
		local target = next_layout(layout.root, leaves(layout.root))
		if not target then
			return
		end
		if layout.zoomed then
			cx:command("zoom")
		end
		rebuild(cx, target)
		cx.layout:even(layout.tab)
	end,
})

-- Focus stays on the same slot, which now shows the pane rotated into it
tern.command({
	id = "rotate-panes",
	title = "Rotate panes",
	run = function(cx)
		local layout = focused_layout(cx)
		if not layout then
			return
		end
		local panes = leaves(layout.root)
		local slot = table.find(panes, layout.focus)
		if not slot or #panes < 2 then
			return
		end
		for index = 2, #panes do
			cx.layout:move(panes[1], panes[index], "swap", KEEP_FOCUS)
		end
		cx.layout:focus(panes[slot % #panes + 1])
	end,
})

local focused_panes = {}
local last_panes = {}

tern.on("focus", function(event)
	local previous = focused_panes[event.tab]
	if previous == event.pane then
		return
	end
	last_panes[event.tab] = previous
	focused_panes[event.tab] = event.pane
end)

tern.on("tab_closed", function(event)
	focused_panes[event.tab] = nil
	last_panes[event.tab] = nil
end)

tern.command({
	id = "last-pane",
	title = "Last pane",
	run = function(cx)
		local tab = focused_tab(cx)
		local pane = tab and last_panes[tab]
		if not pane or cx.session:tab_of(pane) ~= tab then
			return
		end
		cx.layout:focus(pane)
	end,
})

tern.command({
	id = "move-tab",
	title = "Move tab to position…",
	run = function(cx)
		local tab = focused_tab(cx)
		if not tab then
			return
		end
		cx:prompt({ placeholder = "Move tab to position", icon = "terminal", action = "move" })
			:next(function(answer, _, later)
				local position = tonumber(string.match(answer or "", "^%s*(%d+)%s*$"))
				if not later or not position or position < 1 then
					return
				end
				later.layout:order_tab(tab, position)
			end)
	end,
})

local function current_session(cx)
	for _, session in cx.session:sessions() do
		if session.current then
			return session.id
		end
	end
	return nil
end

local SCROLL_MODE = "scroll"
local MAX_LINES = 2000
-- An omp chat reports its whole transcript as the screen, so its height is unknown
local CHAT_PAGE_LINES = 24

local SCROLL_COMMANDS = {
	["line-up"] = "scroll_line_up",
	["line-down"] = "scroll_line_down",
	["half-page-up"] = "scroll_line_up",
	["half-page-down"] = "scroll_line_down",
	["page-up"] = "scroll_page_up",
	["page-down"] = "scroll_page_down",
	top = "scroll_top",
	bottom = "scroll_bottom",
}

-- Tern scrolls by a line or a page only, so half a page is that many lines
local function half_page_lines(screen)
	local page = if screen.surface then CHAT_PAGE_LINES else #screen.lines
	return math.max(1, page // 2)
end

tern.command({
	id = "scroll-mode",
	title = "Scroll mode",
	run = function(cx)
		local pane = cx.session:focused()
		local screen = pane and cx.session:read(pane, { lines = MAX_LINES, scrollback = false })
		if not screen or not screen.lines then
			return
		end
		local half_page = half_page_lines(screen)
		local repeats = { ["half-page-up"] = half_page, ["half-page-down"] = half_page }
		tern.ui.mount(SCROLL_MODE, {
			ui = "scroll",
			slot = "overlay.modal",
			model = {},
			event = function(event, later)
				if event.ev == "quit" then
					tern.ui.unmount(SCROLL_MODE)
					later:command("scroll_bottom")
					return
				end
				for _ = 1, repeats[event.ev] or 1 do
					later:command(SCROLL_COMMANDS[event.ev])
				end
			end,
		})
	end,
})

local TAB_LIST = "tabs"

-- Tern's own cx:pick has no Ctrl+J/K and always starts on the first row
tern.command({
	id = "choose-tab",
	title = "Choose tab…",
	run = function(cx)
		local session = current_session(cx)
		local focused = focused_tab(cx)
		local tabs = {}
		local current = 1
		for _, tab in cx.session:tabs() do
			if tab.session == session then
				table.insert(tabs, {
					label = `{tab.position}  {tab.name or tab.title}`,
					pane = tab.pane,
					current = tab.id == focused,
				})
				if tab.id == focused then
					current = #tabs
				end
			end
		end
		if #tabs == 0 then
			return
		end
		tern.ui.mount(TAB_LIST, {
			ui = "tabs",
			slot = "overlay.modal",
			model = { tabs = tabs, current = current },
			event = function(event, later)
				tern.ui.unmount(TAB_LIST)
				if event.ev == "choose" then
					later.layout:focus(tonumber(event.value))
				end
			end,
		})
	end,
})
