--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)

local Narrow = {}
function Narrow.new(
	host: GuiBase2d,
	settingsFrame: Frame,
	_scale: () -> number,
	scope: Scope.Scope,
	cancel: () -> (),
	onRestore: (() -> ())?
)
	local parked = Gui.frame(host, {
		Name = "HiddenPanelContents",
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		BackgroundTransparency = 1,
	})

	local card = Gui.frame(host, {
		Name = "WidenPanel",
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ClipsDescendants = true,
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		ZIndex = 120,
	})
	local glyph = Icons.mount(card, "Widen", Gui.colors.muted, 24)
	glyph.Position = UDim2.new(0.5, 0, 0.5, -16)

	local message = Gui.label(card, {
		Name = "Message",
		Text = "Make the panel wider to edit",
		TextSize = 12,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -8, 0, 38),
		ZIndex = 121,
	})

	local narrow = false
	local function park(child: Instance)
		if
			narrow
			and child:IsA("GuiObject")
			and child ~= card
			and child ~= parked
			and child.Parent == host
		then
			child.Parent = parked
		end
	end

	local function update()
		local hostSize = PanelScale.logicalSize(host)

		-- PopupResize already supports a 280px logical Settings window.
		-- Native float transforms can put an exact minimum a few millionths below it.
		local pixels = hostSize * PanelScale.scaleOf(host)
		local nextNarrow = pixels.X < 279.99 or pixels.Y < 259.99

		if settingsFrame.Visible then
			local popup = PanelScale.logicalSize(settingsFrame)
			nextNarrow = nextNarrow or popup.X < 279.99 or popup.Y < 259.99
		end

		if narrow ~= nextNarrow then
			narrow = nextNarrow
			if narrow then
				cancel()

				for _, c in host:GetChildren() do
					park(c)
				end
			else
				for _, c in parked:GetChildren() do
					c.Parent = host
				end

				if onRestore then
					-- P499: a maximized dock settles its size over two frames; relayout after both.
					local restore: () -> () = onRestore
					task.defer(function()
						if not scope.destroyed and not narrow then
							restore()
							task.defer(function()
								if not scope.destroyed and not narrow then
									restore()
								end
							end)
						end
					end)
				end
			end
		end

		if card.Visible ~= narrow then
			card.Visible = narrow
		end

		if not narrow then
			return
		end

		local h = hostSize.Y
		glyph.Visible = h >= 58
		message.Position = UDim2.fromScale(0.5, if h >= 58 then 0.5 else 0)
		message.Size = UDim2.new(1, -math.min(8, hostSize.X), 0, math.min(38, h))
	end

	scope:track(host.ChildAdded:Connect(function(child)
		if narrow and child ~= card and child ~= parked then
			task.defer(park, child)
		end
	end))

	scope:track(host:GetPropertyChangedSignal("AbsoluteSize"):Connect(update))
	scope:track(settingsFrame:GetPropertyChangedSignal("Visible"):Connect(update))
	scope:track(settingsFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(update))
	update()

	return { card = card, update = update }
end

return Narrow
