--!strict
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Theme = require(script.Parent.ThemeRegistry)

local Grid = {}

function Grid.new(canvas: Frame, scope: Scope.Scope)
	local root = Gui.frame(canvas, {
		Name = "FlipbookGrid",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Interactable = false,
		Visible = false,
		ZIndex = 3,
	})

	local segments: { Frame } = {}
	local highlight = Theme.highlight(root)
	local themeConnection = Theme.observe(root, function()
		highlight = Theme.highlight(root)

		for _, line in segments do
			line.BackgroundColor3 = highlight
		end
	end)

	if themeConnection then
		scope:track(themeConnection)
	end

	local function render(origin: Vector2, size: Vector2, viewport: Vector2, columns: number, rows: number)
		root.Visible = true
		local used = 0
		local function axis(vertical: boolean, divisions: number)
			local along = if vertical then origin.Y else origin.X
			local across = if vertical then origin.X else origin.Y
			local alongLength = if vertical then size.Y else size.X
			local acrossLength = if vertical then size.X else size.Y

			local from, to =
				math.max(0, along), math.min(along + alongLength, if vertical then viewport.Y else viewport.X)

			local acrossLimit = if vertical then viewport.X else viewport.Y

			if from >= to then
				return
			end

			local solid = divisions > 16
			local function segment(at: number, start: number, length: number)
				used += 1
				local line = segments[used]
				if not line then
					line = Gui.frame(root, {
						Name = "Line",
						ZIndex = 3,
						Interactable = false,
						BackgroundColor3 = highlight,
					})
					segments[used] = line
				end

				line.Position = if vertical then UDim2.fromOffset(at, start) else UDim2.fromOffset(start, at)
				line.Size = if vertical then UDim2.fromOffset(1, length) else UDim2.fromOffset(length, 1)
				line.BackgroundTransparency = if solid then 0.5 else 0.15
				line.Visible = true
			end

			for i = 1, divisions - 1 do
				local at = across + acrossLength * i / divisions
				if at >= 0 and at < acrossLimit then
					if solid then
						segment(at, from, to - from)
					else
						local first = along + math.floor((from - along) / 10) * 10
						for step = first, to, 10 do
							local start = math.max(from, step)
							local length = math.min(to, step + 6) - start
							if length > 0 then
								segment(at, start, length)
							end
						end
					end
				end
			end
		end

		axis(true, columns)
		axis(false, rows)

		for i = used + 1, #segments do
			segments[i].Visible = false
		end
	end

	return {
		render = render,

		hide = function()
			root.Visible = false
		end,
	}
end

return Grid
