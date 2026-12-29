--!strict
-- Shows a list of actions next to a row.
local Gui = require(script.Parent.Parent.Gui)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Submenus = {}

-- Creates the function that shows a list of actions.
function Submenus.create(quick: Context.Context)
	local ports = quick.ports
	local registry = quick.registry

	local function menu(view, point, title, entries, own)
		local width = Helpers.textWidth(title, 13) + 20

		for _, entry in entries do
			width = math.max(width, Helpers.textWidth(entry.title, 15) + (if entry.icon then 48 else 22))
		end

		local w, h = quick.place(view, point, width, Helpers.headerHeight + #entries * Helpers.rowHeight + 4)
		view.title.Text = title
		view.root.Visible = true
		local container = Gui.scroller(view.root, {
			Position = UDim2.fromOffset(4, Helpers.headerHeight),
			Size = UDim2.fromOffset(w - 8, h - Helpers.headerHeight - 4),
			CanvasSize = UDim2.fromOffset(0, #entries * Helpers.rowHeight),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = view.root.ZIndex + 2,
		})
		own:own(container)

		view.entries, view.buttons, view.active = entries, {}, 0
		view.scroll = container

		for index, entry in entries do
			view.buttons[index] = quick.row(
				container,
				own,
				w - 8,
				(index - 1) * Helpers.rowHeight,
				entry,
				entry.run or function() end
			)
		end
	end
	quick.menu = menu

	local function execute(data)
		local allowed, reason = registry:poll(data.id, data.value)
		if not allowed then
			ports.notice(reason or "This action is unavailable right now.", false, quick.anchor)
			return
		end

		local point = quick.anchor + Vector2.new(12, 12)
		quick.applying = true
		quick.close()

		local ok, problem, outcome = registry:run(data.id, data.value)
		quick.applying = false

		if outcome then
			ports.notice(
				outcome.message or "",
				outcome.status == "Applied",
				point,
				if outcome.undo then 4 else nil
			)
		elseif not ok and problem then
			ports.notice(problem, false, point)
		end
	end
	quick.execute = execute
end

return Submenus
