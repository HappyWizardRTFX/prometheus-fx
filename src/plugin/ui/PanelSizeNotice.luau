--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local TextService = game:GetService("TextService")

local Notice = {}
function Notice.new(parent: GuiObject, scope: Scope.Scope)
	local root = Gui.frame(parent, {
		Name = "PanelSizeNotice",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(200, 28),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Visible = false,
		Interactable = false,
		ZIndex = 180,
	})
	Gui.corner(root, 5)

	local icon = Icons.mount(root, "Check", Gui.colors.accent, 14)
	icon.Position = UDim2.new(0, 14, 0.5, 0)

	local caption = Gui.label(root, {
		Name = "Caption",
		Size = UDim2.fromScale(1, 1),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 182,
	})

	local timer: thread? = nil
	local function cancelTimer()
		if timer then
			task.cancel(timer)
			timer = nil
		end
	end

	local function clear()
		cancelTimer()
		root.Visible = false
	end

	local function show(selected: number, applied: number, reset: boolean?)
		if scope.destroyed then
			return
		end

		cancelTimer()

		local text = if reset
			then "Panel size reset to " .. selected .. "%"
			else "Panel size " .. selected .. "%" .. (if applied * 100 < selected - 0.01
				then " — max for this width"
				else "")
		caption.Text = text
		root.Size = UDim2.fromOffset(
			math.ceil(TextService:GetTextSize(text, 12, caption.Font, Vector2.new(4096, 28)).X) + 50,
			28
		)
		root.Visible = true
		timer = task.delay(1.5, function()
			timer = nil

			if not scope.destroyed then
				root.Visible = false
			end
		end)
	end

	scope:own(root)
	scope:addCleanup(cancelTimer)
	return { root = root, caption = caption, show = show, clear = clear }
end

return Notice
