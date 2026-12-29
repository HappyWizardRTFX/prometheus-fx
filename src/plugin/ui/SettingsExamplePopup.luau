--!strict
local Scale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Placement = require(script.Parent.PopoverPlacement)
local Picture = require(script.Parent.ExamplePictureView)
local Help = require(script.Parent.HelpContent)
local HelpView = require(script.Parent.TooltipContentView)
local Theme = require(script.Parent.ThemeRegistry)
local Resize = require(script.Parent.PopupResize)
local Input = require(script.Parent.InputAdapter)
local Layout = require(script.Parent.ExampleLayout)

local Popup = {}
function Popup.new(
	host: Frame,
	anchor: TextButton,
	life: Scope.Scope,
	card: any,
	prefs: any,
	input: Input.Input?,
	saveSize: ((Vector2) -> ())?
)
	local panel = Gui.frame(host, {
		Name = "SettingExample",
		Active = true,
		InputSink = Enum.InputSink.All,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ClipsDescendants = true,
		ZIndex = 111,
	})
	life:own(panel)

	Gui.corner(panel, 6)
	Gui.stroke(panel, Gui.tint("border", Gui.colors.border))

	local scroll = Gui.scroller(panel, {
		Name = "ExampleContent",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 8),
		ScrollBarThickness = 3,
		BorderSizePixel = 0,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 112,
	})
	local pictures = Gui.frame(scroll, { Name = "Pictures", BackgroundTransparency = 1, ZIndex = 112 })

	local text = Gui.frame(scroll, { Name = "Help", BackgroundTransparency = 1, ZIndex = 112 })
	local popup = { panel = panel, view = nil :: any }
	local attemptedVariant: string? = nil
	local function pictureHeight(items: { Layout.Item }, width: number, variant: string): number
		if #items == 0 then
			attemptedVariant = nil
		elseif not popup.view and attemptedVariant ~= variant then
			attemptedVariant = variant
			local pictureLife = Scope.new()
			local visibleItems = if card.id == "radial" or card.variants then items else nil
			local ok, view = pcall(Picture.new, pictures, pictureLife, card, prefs, visibleItems)
			if ok then
				popup.view = view
				life:addCleanup(function()
					pictureLife:destroy()
				end)
			else
				pictureLife:destroy()
				pictures:ClearAllChildren()
				warn("[PFX] Example picture unavailable: " .. tostring(view))
			end
		end

		if popup.view then
			return popup.view.layout(items, width).height
		end

		pictures.Size = UDim2.fromOffset(width, 0)
		return 0
	end

	local placing = false
	local layoutCpu, initialLayoutCpu, layoutCount = 0, 0, 0
	local place: () -> ()
	local natural = Vector2.new(640, 320)
	local sizing: any

	local function requested(): Vector2
		return Vector2.new(
			if (prefs.exampleWidth or 0) > 0 then prefs.exampleWidth else natural.X,
			if (prefs.exampleHeight or 0) > 0 then prefs.exampleHeight else natural.Y
		)
	end

	local boundsPending = false
	local painter = HelpView.new(text, life, function()
		if placing or boundsPending then
			return
		end

		boundsPending = true
		task.defer(function()
			boundsPending = false
			place()
		end)
	end)

	place = function()
		if placing or life.destroyed then
			return
		end

		placing = true
		local began = os.clock()
		local area = Scale.logicalSize(host)
		natural = Vector2.new(math.max(1, math.min(area.X - 16, 920)), natural.Y)

		local dragging = sizing and sizing.active()
		local width =
			math.max(1, math.min(area.X - 16, if dragging then panel.Size.X.Offset else requested().X))
		local inside = math.max(1, width - 16)
		local pictureWidth = math.min(inside, 640)
		local beside = inside >= 852
		local items: { Layout.Item } = {}

		local variant = if card.id == "openNew"
			then prefs.newLeftMenu
			elseif card.id == "radial" then prefs.newRightMenu
			else nil
		local chosen = if card.variants and variant then card.variants[variant] else nil

		-- The sealed radial card gained two Ring frames before the List sequence.
		if card.id == "radial" then
			chosen = if variant == "Ring"
				then { 1, 2, 3, 4, 5 }
				elseif variant == "List" then { 1, 6, 7 }
				else {}
		end

		local n = 0
		local divider: Layout.Item? = nil

		for _, item in card.frames do
			if item.kind == "frame" then
				n += 1
				if not chosen or table.find(chosen, n) then
					if divider and #items > 0 then
						table.insert(items, divider)
					end

					divider = nil
					table.insert(items, item)
				end
			else
				divider = item
			end
		end

		local heightOfPictures = pictureHeight(items, pictureWidth, variant or card.id)
		local model = assert(
			Help.card(
				card.section,
				card.id,
				prefs.mouse,
				prefs.shortcuts,
				{ left = prefs.newLeftMenu, right = prefs.newRightMenu }
			),
			"SettingsExamplePopup: Help.card( card.section, card.id, prefs.mouse, prefs.shortcuts, { left = prefs.newLeftMenu, right = prefs.newRightMenu } )"
		)

		local helpWidth = if beside then inside - pictureWidth - 12 else inside
		pictures.Position = UDim2.fromOffset(0, 0)

		text.Position = if beside
			then UDim2.fromOffset(pictureWidth + 12, 0)
			else UDim2.fromOffset(0, heightOfPictures + 10)
		text.Size = UDim2.fromOffset(helpWidth, 1)

		local helpSize = painter.render(model, helpWidth, 10000)
		text.Size = UDim2.fromOffset(helpSize.X, helpSize.Y)
		local fullHeight = if beside
			then math.max(heightOfPictures, helpSize.Y)
			else text.Position.Y.Offset + helpSize.Y
		natural = Vector2.new(natural.X, math.max(1, math.min(area.Y - 16, fullHeight + 16)))

		local p, anchorSize = Scale.logicalPosition(anchor, host), Scale.logicalSize(anchor, host)

		if not dragging then
			sizing.place(function(extent)
				local rect = Placement.calculate(
					area,
					{ x = p.X, y = p.Y, width = anchorSize.X, height = anchorSize.Y },
					extent
				)

				return Vector2.new(rect.x, rect.y)
			end)
		end

		local height = panel.Size.Y.Offset
		scroll.Size, scroll.CanvasSize = UDim2.new(1, -16, 1, -16), UDim2.fromOffset(0, fullHeight)
		scroll.ScrollingEnabled, scroll.Active = fullHeight > height - 16, fullHeight > height - 16
		panel:SetAttribute("PFXExampleVariant", variant)
		panel:SetAttribute("PFXExampleBeside", beside)

		local duration = os.clock() - began
		layoutCount += 1
		layoutCpu += duration

		if layoutCount == 1 then
			initialLayoutCpu = duration
		end

		panel:SetAttribute("PFXExampleLayoutCpu", layoutCpu)
		panel:SetAttribute("PFXExampleInitialLayoutCpu", initialLayoutCpu)
		panel:SetAttribute("PFXExampleLayoutCount", layoutCount)
		placing = false
	end

	sizing = Resize.new(host, panel, life, input, requested, function(size)
		if saveSize then
			saveSize(size)
		else
			prefs.exampleWidth, prefs.exampleHeight = size.X, size.Y
		end

		place()
	end, nil, nil, Vector2.new(160, 100))
	sizing.handles.Move.Visible = false
	life:track(panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if sizing.active() then
			place()
		end
	end))

	place()

	local connection = Theme.observe(panel, function()
		if life.destroyed then
			return
		end

		if popup.view then
			popup.view.repaint()
		end

		place()
	end)

	if connection then
		life:track(connection)
	end

	life:track(anchor:GetPropertyChangedSignal("AbsolutePosition"):Connect(place))
	life:track(host:GetPropertyChangedSignal("AbsoluteSize"):Connect(place))
	popup.place = place

	return popup
end

return Popup
