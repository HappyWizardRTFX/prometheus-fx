--!strict
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Icons = require(script.Parent.Icons)
local Input = require(script.Parent.InputAdapter)
local Catalogue = require(script.Parent.ExampleCatalogue) :: any
local Popup = require(script.Parent.SettingsExamplePopup)

local Examples = {}

export type History = (string, () -> boolean, () -> boolean, (() -> boolean)?) -> () -> boolean

function Examples.new(
	settingsFrame: Frame,
	_owner: Instance,
	scope: Scope.Scope,
	input: Input.Input?,
	prefs: any,
	saveSize: ((Vector2) -> ())?,
	record: History?
)
	local buttons: { [string]: TextButton } = {}
	local refresh: (() -> ())? = nil

	local function spec(id: string): any
		if id == "Bump" then
			return { legacyBump = true }
		end

		if id == "LifeStripTexture" then
			return Catalogue.Curve_LifeStrip
		end

		return Catalogue[if id:match("^Mouse_") or id:match("^Keys_") then id else "Curve_" .. id]
	end

	local current: Frame? = nil
	local active: TextButton? = nil
	local lifetime: Scope.Scope? = nil
	local activeId: string? = nil
	local epoch = 0

	local shield = Gui.button(settingsFrame.Parent :: Frame, "", {
		Name = "SettingsExampleShield",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Active = true,
		InputSink = Enum.InputSink.All,
		AutoButtonColor = false,
		ZIndex = 110,
	})
	scope:own(shield)

	local function hide()
		local old = lifetime
		current, active, lifetime, refresh, activeId = nil, nil, nil, nil, nil
		shield.Visible = false

		if old then
			old:destroy()
		end
	end

	local function close()
		epoch += 1
		hide()
	end

	local function show(id: string, custom: TextButton?): boolean
		-- Search results anchor the same example card to their own row button.
		local anchor: TextButton? = custom or buttons[id]
		if not anchor then
			return false
		end

		hide()
		local a: Instance? = anchor
		while a and a ~= settingsFrame do
			if a:IsA("GuiObject") and not a.Visible then
				return false
			end

			a = a.Parent
		end

		if not settingsFrame.Visible then
			return false
		end

		local card = spec(id)
		if not card then
			return false
		end

		local life = Scope.new()
		lifetime, active, activeId = life, anchor, id
		local ok: boolean
		local popup: any

		if card.legacyBump then
			ok, popup = pcall(require(script.Parent.BumpExamplePopup).new, settingsFrame, anchor, life, prefs)
		else
			ok, popup = pcall(Popup.new, settingsFrame, anchor, life, card, prefs, input, saveSize)
		end

		if not ok then
			hide()
			warn("[PFX] Example unavailable: " .. tostring(popup))
			return false
		end

		current, refresh = popup.panel, popup.place

		if input then
			input:addModal(shield, popup.panel, life)
		end

		shield.Visible = true
		life:track(anchor.Destroying:Connect(close))
		return true
	end

	local function dismiss(): boolean
		local id, version, anchor = activeId, epoch, active
		if not id then
			return false
		end

		hide()

		if record then
			record("Close Settings example", function()
				return show(id, anchor)
			end, function()
				if activeId ~= id then
					return false
				end

				hide()
				return true
			end, function()
				return version == epoch and settingsFrame.Visible and not scope.destroyed
			end)
		end

		return true
	end

	local function open(id: string, custom: TextButton?): boolean
		local target = custom or buttons[id]
		if active == target and active ~= nil then
			return dismiss()
		end

		epoch += 1
		return show(id, custom)
	end

	local function hit(id: string, event: InputObject?): boolean
		local anchor: TextButton? = buttons[id]

		return anchor ~= nil
			and input ~= nil
			and event ~= nil
			and (Input.isPress(event.UserInputType) or event.UserInputType == Enum.UserInputType.Touch)
			and input:inside(anchor)
	end

	local function register(id: string, card: GuiObject, toggle: boolean)
		if not spec(id) then
			return
		end

		assert(not buttons[id], "Duplicate Settings example: " .. id)

		local compact = card:GetAttribute("PFXSettingLayout") ~= nil
			or id:match("^Mouse_") ~= nil
			or id:match("^Keys_") ~= nil

		local button = Gui.button(card, "", {
			Name = "Example",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = if id:match("^Keys_")
				then UDim2.new(1, -156, 0, 17)
				elseif toggle and compact then UDim2.new(1, -40, 0.5, 0)
				elseif compact then UDim2.new(1, -40, 0, 15)
				elseif toggle then UDim2.new(1, -53, 0.5, 0)
				else UDim2.new(1, -9, 0, 16),
			Size = UDim2.fromOffset(28, 28),
			BackgroundTransparency = 1,
			ZIndex = 99,
		})

		local icon = Icons.mount(button, "Example", Gui.colors.muted, 20)
		Icons.scale(icon, 18 / 20)
		icon.AnchorPoint, icon.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		local picture = icon:FindFirstChildWhichIsA("ImageLabel", true)
		if picture then
			picture.ImageTransparency = 0.25
		end

		button:SetAttribute("HintOnly", true)

		if toggle and not compact then
			local reserved = if id == "TextureCopyLabel" then button.Size.X.Offset else 26

			for _, child in card:GetChildren() do
				if child:IsA("TextLabel") and child.Size.X.Scale == 1 then
					child.Size =
						UDim2.new(1, child.Size.X.Offset - reserved, child.Size.Y.Scale, child.Size.Y.Offset)
				end
			end
		end

		button:SetAttribute("Hint", "Show an example")
		buttons[id] = button
		local cardSpec = spec(id)
		Registry.control(
			button,
			scope,
			"Example." .. id,
			"Show an example · " .. (cardSpec.title or id),
			"Settings",
			"Example",
			function()
				return open(id)
			end
		)

		local parentFeedback = card:FindFirstChild("Feedback")
		local parentStroke = card:FindFirstChild("HoverStroke")
		local function glyphHover(hovered: boolean)
			if picture then
				picture.ImageTransparency = if hovered then 0 else 0.25
			else
				Icons.color(icon, if hovered then Gui.colors.text else Gui.colors.muted)
			end

			if parentFeedback and parentFeedback:IsA("Frame") then
				parentFeedback.Visible = not hovered
			end

			if parentStroke and parentStroke:IsA("UIStroke") then
				parentStroke.Transparency = if hovered then 1 else 0
			end
		end

		scope:track(button.MouseEnter:Connect(function()
			glyphHover(true)
		end))

		scope:track(button.MouseLeave:Connect(function()
			glyphHover(false)
		end))

		scope:track(button:GetPropertyChangedSignal("GuiState"):Connect(function()
			if button.GuiState == Enum.GuiState.Idle then
				glyphHover(false)
			end
		end))

		scope:track(button.Activated:Connect(function()
			open(id)
		end))
	end

	local function outside(event: InputObject, receiver: GuiObject?): boolean
		if input and input:pressConsumed(event) then
			return true
		end

		local panel = current
		if not panel or not input then
			return false
		end

		if event.UserInputType == Enum.UserInputType.MouseWheel then
			return true -- The foreground scrolling frame owns scrolling.
		end

		if not Input.isPress(event.UserInputType) then
			return false
		end

		if Input.isButton(event, "Middle") then
			-- Keep the shield in place until the middle-button drag releases.
			input:blockPress(event)
			return true
		end

		if Input.isButton(event, "Left") and receiver ~= shield then
			local scroll = panel:FindFirstChild("ExampleContent")

			if
				receiver
				and receiver:IsDescendantOf(panel)
				and receiver:GetAttribute("PFXResizeTarget") == true
			then
				return true
			end

			if
				scroll
				and scroll:IsA("ScrollingFrame")
				and scroll.ScrollingEnabled
				and input:inside(scroll)
			then
				local point = input:position(scroll)

				local width = require(script.Parent.PanelScale).logicalSize(scroll).X

				if point.X >= width - scroll.ScrollBarThickness - 2 then
					return true
				end
			end
		end

		if input:claimPress(event) then
			input:blockPress(event)
			dismiss()
		end

		return true
	end

	scope:track(shield.InputBegan:Connect(function(event)
		outside(event, shield)
	end))

	scope:addCleanup(close)

	return {
		setTextureSource = function(_source: () -> ImageLabel?) end,

		available = function(id: string): boolean
			return spec(id) ~= nil
		end,

		refresh = function()
			if refresh then
				refresh()
			end
		end,

		hit = hit,
		register = register,
		open = open,
		close = close,
		dismiss = dismiss,
		shield = shield,
		outside = outside,
		buttons = buttons,

		current = function()
			return current
		end,

		lifetime = function()
			return lifetime
		end,
	}
end

return Examples
