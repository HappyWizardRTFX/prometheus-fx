--!strict
local Gui = require(script.Parent.Gui)
local Tokens = require(script.Parent.ThemeTokens).actionNotice
local Scale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)
local TextService = game:GetService("TextService")

local Notice = {}
function Notice.new(host: GuiObject, scope: Scope.Scope)
	local pill = Gui.label(host, {
		Name = "ActionNotice",
		Visible = false,
		Interactable = false,
		Active = false,
		Text = "",
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		ZIndex = 155,
		BackgroundTransparency = 0,
	})
	Gui.corner(pill, 6)

	scope:own(pill)
	local outline: Frame? = nil
	local hideTimer: thread? = nil
	local strokeTimer: thread? = nil
	local function clear()
		if hideTimer then
			task.cancel(hideTimer)
			hideTimer = nil
		end

		if strokeTimer then
			task.cancel(strokeTimer)
			strokeTimer = nil
		end

		if outline then
			outline:Destroy()
			outline = nil
		end

		pill.Visible = false
	end

	scope:addCleanup(clear)

	local function show(
		message: string,
		changed: boolean,
		source: GuiObject | Vector2?,
		duration: number?,
		compact: boolean?
	)
		clear()
		local extent = Scale.logicalSize(host)
		local target = if typeof(source) == "Instance" and source.Visible then source else nil
		local origin = if typeof(source) == "Vector2" then source else Vector2.new(12, extent.Y - 42)

		if target then
			local position, size = Scale.logicalPosition(target, host), Scale.logicalSize(target, host)
			origin = position + Vector2.new(size.X + 8, size.Y / 2)

			if changed and target:GetAttribute("PFXRailSlot") == nil then
				local highlight = Gui.frame(target, {
					Name = "AppliedStroke",
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
					ZIndex = target.ZIndex + 2,
					Interactable = false,
				})

				local corner = target:FindFirstChildOfClass("UICorner")
				outline = highlight
				Gui.corner(highlight, if corner then corner.CornerRadius.Offset else 6)

				local stroke = Gui.stroke(highlight, Gui.tint("accent", Gui.colors.accent), 2.5)
				stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner

				strokeTimer = task.delay(0.18, function()
					strokeTimer = nil

					if outline then
						outline:Destroy()
						outline = nil
					end
				end)
			end
		end

		if message == "" then
			return
		end

		local fontSize = if compact then 11 else 14
		local measured = TextService:GetTextSize(message, fontSize, pill.Font, Vector2.new(4096, 20))
		local width =
			math.max(1, math.min(extent.X - 8, math.ceil(measured.X) + (if compact then 12 else 20)))

		local text =
			TextService:GetTextSize(message, fontSize, pill.Font, Vector2.new(math.max(1, width - 12), 4096))
		local height = math.max(if compact then 20 else 28, math.ceil(text.Y) + (if compact then 4 else 8))

		pill.TextSize = fontSize
		local x, y = origin.X, origin.Y

		if target then
			y -= height / 2

			if x + width > extent.X - 4 then
				x = Scale.logicalPosition(target, host).X - width - 8
			end
		end

		pill.Text = message
		Gui.paint(
			pill,
			"BackgroundColor3",
			Gui.tint(
				if changed then "panel" else "buttonFill",
				if changed then Tokens.appliedFill else Tokens.quietFill
			)
		)

		Gui.paint(pill, "TextColor3", if changed then Tokens.appliedText else Tokens.quietText)
		pill.Position = UDim2.fromOffset(
			math.clamp(x, 4, math.max(4, extent.X - width - 4)),
			math.clamp(y, 4, math.max(4, extent.Y - height - 4))
		)
		pill.Size, pill.Visible = UDim2.fromOffset(width, height), true
		hideTimer = task.delay(duration or 2.5, function()
			hideTimer = nil
			pill.Visible = false
		end)
	end

	return { show = show, clear = clear, pill = pill }
end

return Notice
