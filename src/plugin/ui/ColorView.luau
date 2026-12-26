--!strict
local PanelScale = require(script.Parent.PanelScale)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Types = require(script.Parent.Parent.Shared.Types)
local Viewport = require(script.Parent.Viewport)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Commands = require(script.Parent.Parent.editor.Commands)
local Store = require(script.Parent.Parent.studio.DocumentStore)
local Builtins = require(script.Parent.Parent.editor.ColorPresets)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Picker = require(script.Parent.ColorPicker)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Palette = require(script.Parent.SavedColorPalette)
local Numeric = require(script.Parent.NumericControl)
local Shelf = require(script.Parent.ColorPresetShelf)
local Layout = require(script.Parent.Parent.editor.PresetLayout)
local Action = require(script.Parent.ActionLease)
local Draft = require(script.Parent.TextDraft)
local ColorGesture = require(script.Parent.Parent.editor.ColorGesture)
local ColorBrightnessGesture = require(script.Parent.Parent.editor.ColorBrightnessGesture)
local WheelSteps = require(script.Parent.WheelSteps)
local brightnessDragSteps = { base = 0.02, shift = 0.1, ctrl = 0.005 }
local ColorMath = require(script.Parent.Parent.editor.ColorMath)
local Chroma = require(script.Parent.Parent.editor.ColorChroma)
local NumberFormat = require(script.Parent.Parent.editor.NumberFormat)
local Help = require(script.Parent.HelpContent)
local RampLayout = require(script.Parent.Parent.editor.ColorRampLayout)
local RampResize = require(script.Parent.ColorRampResize)
local StopStrip = require(script.Parent.ColorStopStrip)
local StopLayout = require(script.Parent.ColorStopLayout)
local View = {}
local function removeTint(color: Color3): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s, math.max(v, 0.6))
end
function View.new(
	parent: Frame,
	overlay: Frame,
	input: Input.Input,
	scope: Scope.Scope,
	pluginInstance: Plugin,
	getSession: () -> Session.Session?,
	perform: (Commands.Command) -> boolean,
	crossing: () -> boolean,
	snap: () -> number?,
	hint: ((TextButton, string, Scope.Scope?) -> ())?,
	palettePort: Palette.Port?,
	layoutPort: Layout.Port?,
	rampPort: RampResize.Port?,
	pickerRectangle: Picker.RectanglePort?,
	axisColor: () -> Color3
)
	local colorViewport = Gui.scroller(parent, {
		Name = "ColorViewport",
		Size = UDim2.fromScale(1, 1),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
		Visible = false,
	})
	local root = Gui.frame(colorViewport, {
		Name = "ColorGradient",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		Active = true,
		Visible = false,
	})
	local contentExtra = 0
	local function fitColor()
		local h = math.max(338 + contentExtra, PanelScale.logicalSize(colorViewport).Y)
		colorViewport.CanvasSize = UDim2.fromOffset(0, h)
		root.Size = UDim2.new(1, if h > PanelScale.logicalSize(colorViewport).Y then -4 else 0, 0, h)
		colorViewport.Visible = root.Visible
	end
	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(fitColor))
	scope:track(colorViewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitColor))
	fitColor()
	local rampInset = RampLayout.defaultInset
	local defaultBottom = RampLayout.defaultTop + RampLayout.defaultHeight
	local defaultPosition = UDim2.new(0.5, 0, 0, RampLayout.defaultTop)
	local defaultSize = UDim2.new(1, -2 * rampInset, 0, RampLayout.defaultHeight)
	local stopTop, inspectorTop = defaultBottom, defaultBottom + 31
	local rampLayout: any
	local ramp = Gui.frame(root, {
		Name = "GradientRamp",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = defaultPosition,
		Size = defaultSize,
		BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
		Active = true,
	})
	require(script.Parent.Tooltip).gestures(ramp, "Ramp", "Color gradient", scope)
	Gui.corner(ramp, 8)
	ramp.ClipsDescendants = true
	-- Child gradient strips use rectangular clipping. Cover only the area outside
	-- the same 8px curve, keeping coincident RGB stops and the hit surface intact.
	local edge = Gui.frame(ramp, {
		Name = "RoundedEdge",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Interactable = false,
		ZIndex = ramp.ZIndex + 1,
	})
	Gui.corner(edge, 8)
	local outer = Instance.new("UIStroke")
	outer.Name = "Outer"
	outer.BorderStrokePosition = Enum.BorderStrokePosition.Outer
	outer.Thickness = 8
	outer.Color = root.BackgroundColor3
	outer.Parent = edge
	scope:track(root:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
		outer.Color = root.BackgroundColor3
	end))
	local border = Gui.stroke(edge, Gui.tint("border", Gui.colors.border))
	border.BorderStrokePosition = Enum.BorderStrokePosition.Inner
	ramp:SetAttribute("PFXUserColor", true)
	local stopLayer = Gui.frame(root, {
		Name = "Stops",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, stopTop),
		Size = UDim2.new(1, 20 - 2 * rampInset, 0, 26),
		BackgroundTransparency = 1,
		Active = true,
	})
	local stopStrip = StopStrip.new(stopLayer, ramp, scope)
	local timeLabels: { TextLabel } = {}
	local function defaultTick(t: number): UDim2
		return UDim2.new(t, math.round(rampInset * (1 - 2 * t)), 0, RampLayout.defaultTop - 19)
	end
	for i = 0, 10 do
		timeLabels[i + 1] = Gui.label(root, {
			Text = Gui.number(i / 10),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = defaultTick(i / 10),
			Size = UDim2.fromOffset(28, 16),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 10,
			TextColor3 = axisColor(),
		})
	end
	local axisInk = axisColor()
	local function fitTimeLabels()
		local stride = Viewport.timeLabelStride(PanelScale.logicalSize(ramp).X)
		for i, label in timeLabels do
			label.Visible = (i - 1) % stride == 0
		end
	end
	scope:track(ramp:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitTimeLabels))
	fitTimeLabels()
	local markers: { TextButton } = {}
	local markerPaint: { (boolean?, string?) -> () } = {}
	local stopColors: { Color3 } = {}
	local paintedSource: Types.ValueSource? = nil
	local segments: { { frame: Frame, gradient: UIGradient, left: Color3?, right: Color3? } } = {}
	local render: () -> ()
	local commitFields: () -> boolean
	local closeShelf: () -> () = function() end
	local actionGeneration: () -> number = function()
		return 0
	end
	local pickerOwner: Session.Session? = nil
	local pickerKey: string? = nil
	local pickerEpoch = 0
	local pickerToken: string? = nil
	local lastPickerColor: Color3? = nil
	local picker = Picker.new(overlay, input, scope, function(color)
		local s = getSession()
		if s and s == pickerOwner and pickerKey and s.epoch == pickerEpoch and not s.ending then
			if not pickerToken and not s.operation and s:begin(nil, true) then
				pickerToken = if s.operation then s.operation.token else nil
			end
			if s.operation and s.operation.token == pickerToken then
				Chroma.forget(pickerKey, s.document.id)
				s:command({
					kind = "Edit",
					keyId = pickerKey,
					color = { r = color.R, g = color.G, b = color.B },
				})
			end
		end
	end, function(cancel, acceptedColor)
		local s = pickerOwner
		local token = pickerToken
		local epoch = pickerEpoch
		pickerOwner = nil
		pickerKey = nil
		pickerToken = nil
		if s and s.operation and s.operation.token == token then
			if cancel then
				s:cancel()
			else
				s:commit()
				s:settle()
				if
					s == getSession()
					and s.epoch == epoch
					and s.lastResult
					and (
						s.lastResult.status == "Applied"
						or s.lastResult.status == "Unchanged"
						or (s.lastResult.status == "Pending" and s.lastResult.authorApplied)
					)
				then
					lastPickerColor = acceptedColor
				end
			end
		end
		render()
	end, function()
		local s = pickerOwner
		return if s
				and s == getSession()
				and s.epoch == pickerEpoch
				and (not pickerToken or (s.operation and s.operation.token == pickerToken))
			then { owner = Draft.owner(s), epoch = s.epoch, revision = s.revision, keyId = pickerKey }
			else nil
	end, palettePort, pickerRectangle)
	local function settlePickerHistory(): boolean
		local s = pickerOwner
		if not picker.frame.Visible or not s then
			return true
		end
		if not picker.settle() then
			return false
		end
		if s.operation and s.operation.token == pickerToken then
			s:commit()
			s:settle()
			if s.operation then
				return false
			end
		end
		pickerToken = nil
		return true
	end
	local function pickerPointColor(s: Session.Session, index: number): Color3
		local point = Gradient.at(s.document.source, index)
		return Color3.new(point.r, point.g, point.b)
	end
	local function syncPickerHistory()
		local s = pickerOwner
		if not picker.frame.Visible or not s or s ~= getSession() or pickerToken then
			return
		end
		for index, key in s.document.source.channels.r.keys do
			if key.id == pickerKey then
				pickerEpoch = s.epoch
				picker.open(pickerPointColor(s, index))
				return
			end
		end
		picker.close(true, true)
	end
	if hint and picker.palette then
		hint(
			picker.palette.trash,
			"Clear the selected saved color. Drag a slot here to delete it; right-click for Clear all saved colors.",
			scope
		)
	end
	local function openPicker()
		closeShelf()
		if not commitFields() then
			return
		end
		local s = getSession()
		if s and s.ending then
			s:settle()
		end
		if not s or not s.activeId or not s:isEditable() then
			return
		end
		local c = s.document.source.channels.r
		if not c then
			return
		end
		for i, key in c.keys do
			if key.id == s.activeId then
				if not s:begin(nil, true) then
					return
				end
				pickerOwner = s
				pickerKey = key.id
				pickerEpoch = s.epoch
				pickerToken = if s.operation then s.operation.token else nil
				picker.open(pickerPointColor(s, i))
				return
			end
		end
	end
	local time = Gui.textbox(
		root,
		{ Name = "ColorTime", Position = UDim2.fromOffset(18, 206), Size = UDim2.fromOffset(100, 30) }
	)
	local hex = Gui.textbox(
		root,
		{ Name = "ColorHex", Position = UDim2.fromOffset(130, 206), Size = UDim2.fromOffset(104, 30) }
	)
	local timeLabel = Gui.label(root, {
		Text = "Time",
		Position = UDim2.fromOffset(12, 184),
		Size = UDim2.fromOffset(26, 26),
		TextSize = 10,
	})
	local colorLabel = Gui.label(root, {
		Text = "Color",
		Position = UDim2.fromOffset(12, 212),
		Size = UDim2.fromOffset(28, 26),
		TextSize = 10,
	})
	local swatch = Gui.button(
		root,
		"",
		{ Name = "SelectedColor", Position = UDim2.fromOffset(50, 212), Size = UDim2.fromOffset(146, 26) }
	)
	if hint then
		hint(swatch, "Point color — Click to pick a new color for the selected point.", scope)
	end
	local chip = Gui.frame(swatch, {
		Name = "ColorChip",
		Position = UDim2.fromOffset(4, 3),
		Size = UDim2.fromOffset(60, 20),
		Interactable = false,
	})
	chip:SetAttribute("PFXUserColor", true)
	Gui.corner(chip, 3)
	hex.Parent, hex.Position, hex.Size, hex.TextSize =
		swatch, UDim2.fromOffset(70, 0), UDim2.fromOffset(72, 26), 10
	hex.BackgroundTransparency = 1
	time.Position, time.Size = UDim2.fromOffset(50, 184), UDim2.fromOffset(116, 26)
	local stopTitle = Gui.label(root, {
		Name = "StopTitle",
		Text = "P1",
		Position = UDim2.fromOffset(174, 184),
		Size = UDim2.fromOffset(64, 26),
		TextSize = 10,
	})
	local selectedHint = Gui.label(root, {
		Name = "StopHint",
		Text = "Click a point to edit it. Ctrl + click or double-click adds one.",
		Position = UDim2.fromOffset(12, inspectorTop + 8),
		Size = UDim2.new(1, -24, 0, 40),
		TextSize = 10,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local remove = Gui.button(root, "", {
		Name = "DeleteStop",
		Position = UDim2.new(1, -38, 0, 184),
		Size = UDim2.fromOffset(26, 26),
	})
	local removeOutline = Icons.mount(remove, "RemovePoint", Gui.colors.text, 16)
	local removeMinus = Icons.mount(remove, "RemovePointMinus", Gui.colors.text, 16)
	removeMinus:SetAttribute("PFXUserColor", true)
	remove:SetAttribute("PFXCompactHint", true)
	if hint then
		hint(remove, "Delete point — Remove the selected color point from the gradient.", scope)
	end
	local function active(): (Session.Session?, Types.Key?)
		local s = getSession()
		if not s or s.document.source.kind ~= "ColorGradient" then
			return nil, nil
		end
		for _, k in s.document.source.channels.r.keys do
			if k.id == s.activeId then
				return s, k
			end
		end
		return s, nil
	end
	local function context(): Draft.Context?
		local s, k = active()
		return if s
				and k
				and not picker.frame.Visible
			then { owner = Draft.owner(s), epoch = s.epoch, revision = s.revision, keyId = k.id }
			else nil
	end
	local function beforeAction(_right: boolean): boolean
		return commitFields()
	end
	local swatchAction = Action.bind(
		swatch,
		scope,
		input,
		context,
		function()
			return actionGeneration()
		end,
		beforeAction,
		function()
			openPicker()
			return picker.frame.Visible
		end
	)
	local deleteAction = Action.bind(
		remove,
		scope,
		input,
		context,
		function()
			return actionGeneration()
		end,
		beforeAction,
		function()
			local s, k = active()
			return s ~= nil
				and k ~= nil
				and s:isEditable()
				and perform({
					kind = "Delete",
					keyId = k.id,
					ids = if s.selection[k.id] then table.clone(s.selection) else nil,
				})
		end
	)
	Registry.control(
		swatch,
		scope,
		"Color.EditStop",
		"Edit selected color stop",
		"Color",
		"Color",
		swatchAction.invoke
	)
	Registry.control(
		remove,
		scope,
		"Color.DeleteStop",
		"Delete selected color stop",
		"Color",
		"RemovePoint",
		deleteAction.invoke
	)
	local timeDraft = Draft.bind(time, scope, context, function(text, keyId)
		local s, k = active()
		local n = Arithmetic.evaluate(text, if k then k.t else nil)
		if not s or not k or not n or k.id ~= keyId then
			return false
		end
		n = math.clamp(n, 0, 1)
		return n == k.t
			or perform({
				kind = "Move",
				keyId = k.id,
				ids = { [k.id] = true },
				dt = n - k.t,
				dv = 0,
				crossing = crossing(),
			})
	end, function()
		local _, key = active()
		return if key then key.t else nil
	end)
	local hexDraft = Draft.bind(hex, scope, context, function(text, keyId)
		local s, k = active()
		local ok, c = pcall(Color3.fromHex, text)
		if not s or not k or not ok or k.id ~= keyId then
			return false
		end
		local value = Gradient.at(s.document.source, table.find(s.document.source.channels.r.keys, k) or 1)
		if c.R == value.r and c.G == value.g and c.B == value.b then
			return true
		end
		Chroma.forget(k.id, s.document.id)
		return perform({ kind = "Edit", keyId = k.id, color = { r = c.R, g = c.G, b = c.B } })
	end)
	local timeOwner: Session.Session? = nil
	local timeToken: string? = nil
	local timeKey: string? = nil
	local timeEpoch = 0
	local fieldStrokeColor = Gui.tint("accent", Gui.colors.accent)
	time:SetAttribute("PFXCurveFieldHintMultiplier", 3)
	timeLabel:SetAttribute("PFXCurveFieldHintMultiplier", 3)
	local timeNumeric = Numeric.attach(time, input, scope, {
		caption = timeLabel,
		wheel = {
			hoverColor = fieldStrokeColor,
			showFocusStroke = true,
			steps = function()
				return WheelSteps.get("Time")
			end,
			prepare = function()
				if time:IsFocused() or timeDraft.retain() then
					if not timeDraft.commit() then
						return false
					end
					timeDraft.cancel()
					time:ReleaseFocus(false)
				end
				local s = active()
				if s and s.ending then
					s:settle()
				end
				return s ~= nil and not s.ending
			end,
			valid = function()
				local s, k = active()
				return s ~= nil
					and k ~= nil
					and s == timeOwner
					and s.epoch == timeEpoch
					and k.id == timeKey
					and s.operation ~= nil
					and s.operation.token == timeToken
			end,
		},
		steps = { 0.1, 0.01, 0.001 },
		initialStep = 0.01,
		read = function()
			if picker.frame.Visible then
				return nil
			end
			local _, k = active()
			return if k then k.t else nil
		end,
		beforeDrag = function()
			timeDraft.cancel()
			time:ReleaseFocus(false)
		end,
		step = function()
			return 0.01
		end,
		clamp = function(n)
			return math.clamp(n, 0, 1)
		end,
		begin = function()
			local s = active()
			if not s or not s:begin() then
				return false
			end
			timeOwner = s
			timeToken = if s.operation then s.operation.token else nil
			timeKey = s.activeId
			timeEpoch = s.epoch
			return true
		end,
		change = function(n)
			local s, k = active()
			return s ~= nil
				and k ~= nil
				and s == timeOwner
				and s.epoch == timeEpoch
				and k.id == timeKey
				and s.operation ~= nil
				and s.operation.token == timeToken
				and s:command({
					kind = "Move",
					ids = { [k.id] = true },
					keyId = k.id,
					dt = n - k.t,
					dv = 0,
					crossing = crossing(),
				})
		end,
		finish = function(cancel)
			local s, token = timeOwner, timeToken
			timeOwner, timeToken, timeKey = nil, nil, nil
			if s and s.operation and s.operation.token == token then
				if cancel or s ~= getSession() then
					s:cancel()
				else
					s:commit()
				end
			end
		end,
	})
	timeDraft.enableLive(timeNumeric.options)
	local previousId: string? = nil
	local function brightness(target: GuiObject, marker: TextButton?)
		if not input.wheel then
			return
		end
		local owner: Session.Session? = nil
		local token: string? = nil
		local keyId: string? = nil
		local epoch = 0
		local h, saturation, initial = 0, 0, 0
		local function color(): Color3?
			local s, k = active()
			if
				not s
				or not k
				or picker.frame.Visible
				or (marker and marker:GetAttribute("KeyId") ~= k.id)
			then
				return nil
			end
			local p = Gradient.at(s.document.source, table.find(s.document.source.channels.r.keys, k) or 1)
			return Color3.new(p.r, p.g, p.b)
		end
		local function owns(): boolean
			local s, k = active()
			return s ~= nil
				and k ~= nil
				and s == owner
				and s.epoch == epoch
				and k.id == keyId
				and s.operation ~= nil
				and s.operation.token == token
		end
		input.wheel.attach({ target }, {
			visual = if marker then marker:FindFirstChild("Visual") :: GuiObject? else nil,
			hoverColor = fieldStrokeColor,
			focusTarget = if marker then nil else hex,
			steps = function()
				return WheelSteps.get("Lightness")
			end,
			prepare = function()
				return commitFields() and color() ~= nil
			end,
			read = function()
				local c = color()
				if not c then
					return nil
				end
				local _, _, l = ColorMath.toHSL(c)
				return l
			end,
			clamp = function(n)
				return math.clamp(n, 0, 1)
			end,
			begin = function()
				local session, k = active()
				local c = color()
				if not session or not k or not c then
					return false
				end
				if session.ending then
					session:settle()
				end
				if not session:begin() then
					return false
				end
				owner, keyId, epoch, token =
					session, k.id, session.epoch, if session.operation then session.operation.token else nil
				h, saturation, initial = Chroma.resolve(k.id, c, session.document.id)
				return token ~= nil
			end,
			valid = owns,
			change = function(n)
				if not owns() or not owner or not keyId then
					return false
				end
				local c = ColorMath.fromHSL(h, saturation, n)
				return owner:command({ kind = "Edit", keyId = keyId, color = { r = c.R, g = c.G, b = c.B } })
			end,
			finish = function(cancel)
				if owner and owner.operation and owner.operation.token == token then
					if cancel then
						owner:cancel()
					else
						owner:commit()
					end
				end
				owner = nil
			end,
			format = function(n)
				local delta = (n - initial) * 100
				return "Brightness " .. (if delta >= 0 then "+" else "") .. NumberFormat.display(delta) .. "%"
			end,
		}, scope)
	end
	brightness(swatch, nil)
	local previousAt = 0
	local renderedSession: Session.Session? = nil
	local selectFirst = false
	-- Delete every selected stop in one step; with all selected, keep the first.
	local function deleteSelectedStops(s: Session.Session): boolean
		local keys = s.document.source.channels.r.keys
		local ids: { [string]: boolean } = {}
		local count, first = 0, nil :: Types.Key?
		for _, key in keys do
			if s.selection[key.id] then
				ids[key.id] = true
				count += 1
			end
			if not first or key.t < first.t then
				first = key
			end
		end
		if count == 0 then
			return false
		end
		if count >= #keys and first then
			ids[first.id] = nil
			count -= 1
		end
		local anyId: string? = next(ids)
		if count == 0 or not anyId then
			return false
		end
		return perform({ kind = "Delete", keyId = anyId, ids = ids })
	end
	local function press(marker: TextButton, event: InputObject)
		if not Input.isPress(event.UserInputType) or input:isBlocked(event) then
			return
		end
		if input.active and input.state ~= "Wheel" then
			return
		end
		local pressedSession = getSession()
		local pressedEpoch = if pressedSession then pressedSession.epoch else -1
		local id = marker:GetAttribute("KeyId")
		if not input:claimPress(event) then
			return
		end
		if input.state == "Wheel" then
			input:finish(false)
		end
		if not commitFields() then
			return
		end
		input:captureModifiers(event)
		input:blur()
		local s = getSession()
		if picker.frame.Visible then
			return
		end
		if s and s.ending then
			s:settle()
		end
		if
			not s
			or s ~= pressedSession
			or s.epoch ~= pressedEpoch
			or s ~= renderedSession
			or not s:isEditable()
		then
			return
		end
		local key: Types.Key? = nil
		for _, candidate in s.document.source.channels.r.keys do
			if candidate.id == id then
				key = candidate
				break
			end
		end
		if not key then
			return
		end
		if input:matches("lightness", event, "drag", marker) then
			previousId = nil
			s:select({ [key.id] = true }, key.id)
			local gesture = ColorBrightnessGesture.begin(s, key.id)
			if not gesture then
				return
			end
			input:begin(event, stopLayer, function(_, delta)
				local steps, modifiers = brightnessDragSteps, input.modifiers
				local step = if MouseGestures.held("small", input.mouseSettings, modifiers)
					then steps.ctrl
					else if MouseGestures.held("big", input.mouseSettings, modifiers)
						then steps.shift
						else steps.base
				if not gesture.move(delta.Y, step) then
					input:finish(true)
				end
			end, gesture.finish, true)
			return
		end
		if next(s.selection) ~= nil and input:matches("deleteSelectedKeys", event, nil, marker) then
			previousId = nil
			deleteSelectedStops(s)
			return
		end
		if input:matches("deleteStop", event, nil, marker) then
			previousId = nil
			perform({
				kind = "Delete",
				keyId = key.id,
				ids = if s.selection[key.id] then table.clone(s.selection) else nil,
			})
			return
		end
		if input:matches("editStop", event, nil, marker) then
			s:select({ [key.id] = true }, key.id)
			openPicker()
			return
		end
		if not Input.isButton(event, "Left") then
			return
		end
		local duplicate = MouseGestures.held("copy", input.mouseSettings, input.modifiers)
		-- Ctrl + click also adds a stop to the selection unless Ctrl is the copy key.
		local ctrl = input.modifiers.LeftControl == true or input.modifiers.RightControl == true
		local shift = not duplicate
			and (MouseGestures.held("colorMulti", input.mouseSettings, input.modifiers) or ctrl)
		local ids: { [string]: boolean } = {}
		for _, candidate in s.document.source.channels.r.keys do
			if s.selection[candidate.id] then
				ids[candidate.id] = true
			end
		end
		if shift and ids[key.id] then
			ids[key.id] = nil
			local activeId = if s.activeId and ids[s.activeId] then s.activeId else nil
			if not activeId then
				for _, candidate in s.document.source.channels.r.keys do
					if ids[candidate.id] then
						activeId = candidate.id
						break
					end
				end
			end
			previousId = nil
			s:select(ids, activeId)
			return
		end
		if duplicate or (not shift and not ids[key.id]) then
			ids = {}
		end
		ids[key.id] = true
		s:select(ids, key.id)
		local count = 0
		for _ in ids do
			count += 1
		end
		if
			not duplicate
			and not shift
			and count == 1
			and MouseGestures.value("editStop", input.mouseSettings) == "Left double-click"
			and previousId == key.id
			and os.clock() - previousAt < 0.28
		then
			previousId = nil
			openPicker()
			return
		end
		previousId = if shift or count > 1 then nil else key.id
		previousAt = os.clock()
		local gesture = ColorGesture.begin(s, key.id, duplicate, crossing(), snap(), ids)
		if not gesture then
			return
		end
		-- A plain click on a member of a group, released without dragging,
		-- narrows the selection to that point (and arms its double-click).
		local narrow, moved = not duplicate and not shift and count > 1, false
		local held: StopLayout.Held? = nil
		local began = input:position(stopLayer)
		local lastPoint = began
		local function sample(point: Vector2, delta: Vector2)
			lastPoint = point
			if not moved and math.abs(delta.X) >= 1 then
				moved = true
				previousId = nil
				input:forgetClick(marker)
			end
			local width = math.max(1, PanelScale.logicalSize(ramp).X)
			local dt = delta.X / width
			local escaped = false
			if held then
				if not held.detached then
					local candidateTime = gesture.timeAt(dt)
					if candidateTime then
						escaped = StopLayout.updateHold(held, candidateTime, width, PanelScale.scaleOf(ramp))
					end
				end
				if held.detached then
					dt = PanelScale.mapPoint(point, stopLayer, ramp).X / width - key.t
				end
			end
			gesture.move(dt)
			if escaped then
				-- A snapped or clamped sample can detach without changing the document.
				s:emit()
			end
		end
		input:begin(
			event,
			stopLayer,
			sample,
			function(cancel)
				if held and not cancel then
					local point = input:position(stopLayer)
					local size = PanelScale.logicalSize(stopLayer)
					point = Vector2.new(math.clamp(point.X, 0, size.X), math.clamp(point.Y, 0, size.Y))
					local delta = point - began
					if point ~= lastPoint and (moved or delta.Magnitude >= 6) then
						sample(point, delta)
					end
				end
				stopStrip.holdStop(nil, nil)
				gesture.finish(cancel)
				if narrow and not cancel and not moved and not s.closed and getSession() == s then
					s:select({ [key.id] = true }, key.id)
					previousId, previousAt = key.id, os.clock()
				end
			end,
			nil,
			function()
				return duplicate and not MouseGestures.held("copy", input.mouseSettings, input.modifiers)
			end
		)
		if not duplicate and count == 1 then
			held = stopStrip.holdStop(key.id, s)
		end
	end
	local blankAt: number? = nil
	local blankOwner: Session.Session? = nil
	local blankEpoch = 0
	local blankX = 0
	local function pressRamp(event: InputObject)
		if
			picker.frame.Visible
			or (rampLayout and rampLayout.press(event))
			or input:isBlocked(event, ramp)
		then
			return
		end
		if not Input.isPress(event.UserInputType) then
			return
		end
		if not input:claimPress(event) or not commitFields() then
			return
		end
		input:captureModifiers(event)
		local s = getSession()
		if not s or s ~= renderedSession or not s:isEditable() then
			return
		end
		if s.ending then
			s:settle()
		end
		local x = input:position(ramp).X
		local double = blankAt ~= nil
			and blankOwner == s
			and blankEpoch == s.epoch
			and os.clock() - blankAt < 0.28
			and math.abs(x - blankX) <= 8
		local gesture = input:snapshot(event, nil, ramp)
		if
			next(s.selection) ~= nil
			and MouseGestures.matches("deleteSelectedKeys", gesture, input.mouseSettings)
		then
			deleteSelectedStops(s)
			blankAt, blankOwner = nil, nil
			return
		end
		local last = MouseGestures.matches("lastStopClick", gesture, input.mouseSettings)
			or (
				Input.isButton(event, "Left")
				and double
				and MouseGestures.held("lastStop", input.mouseSettings, input.modifiers)
			)
		if
			last
			or MouseGestures.matches("addStop", gesture, input.mouseSettings)
			or (Input.isButton(event, "Left") and double and not input:modified(event))
		then
			local t = math.clamp(x / math.max(1, PanelScale.logicalSize(ramp).X), 0, 1)
			for _, key in s.document.source.channels.r.keys do
				if math.abs(key.t - t) < 1e-6 then
					s:select({ [key.id] = true }, key.id)
					blankAt = nil
					return
				end
			end
			local chosen = if last then lastPickerColor else nil
			local addedColor = if chosen then { r = chosen.R, g = chosen.G, b = chosen.B } else nil
			if perform({ kind = "Add", t = t, color = addedColor }) then
				for _, key in s.document.source.channels.r.keys do
					if math.abs(key.t - t) < 1e-6 then
						s:select({ [key.id] = true }, key.id)
					end
				end
			end
			blankAt, blankOwner = nil, nil
			return
		end
		if not input:modified(event) and next(s.selection) ~= nil then
			-- A plain click on empty gradient space clears the stop selection.
			s:select({}, nil)
		end
		blankX, blankAt = x, os.clock()
		blankOwner, blankEpoch = s, s.epoch
	end
	scope:track(ramp.InputBegan:Connect(pressRamp))
	local function visibleInsideRoot(control: GuiObject): boolean
		local current: Instance? = control
		while current and current ~= root do
			if current:IsA("GuiObject") and not current.Visible then
				return false
			end
			current = current.Parent
		end
		return current == root
	end
	local function hitInteractiveControl(): boolean
		for _, descendant in root:GetDescendants() do
			if
				(descendant:IsA("GuiButton") or descendant:IsA("TextBox"))
				and visibleInsideRoot(descendant)
				and input:inside(descendant)
			then
				return true
			end
		end
		return false
	end
	local function deferEmptySpacePress(zone: GuiObject, event: InputObject, checkControls: boolean)
		if picker.frame.Visible or not Input.isPress(event.UserInputType) or input:isBlocked(event, zone) then
			return
		end
		input:captureModifiers(event)
		local gesture = input:snapshot(event, nil, zone)
		local deleteSelected = MouseGestures.matches("deleteSelectedKeys", gesture, input.mouseSettings)
		local plain = not input:modified(event)
		if not plain and not deleteSelected then
			return
		end
		task.defer(function()
			local s = getSession()
			if not s or s ~= renderedSession or next(s.selection) == nil or picker.frame.Visible then
				return
			end
			if checkControls and (input.active or hitInteractiveControl()) then
				return
			end
			if not input:claimPress(event) then
				return
			end
			if s.ending then
				s:settle()
			end
			if not commitFields() then
				return
			end
			if deleteSelected then
				if s:isEditable() then
					deleteSelectedStops(s)
				end
			else
				s:select({}, nil)
			end
		end)
	end
	-- A plain click on empty stop-band or inspector space clears the stop selection
	-- with any mouse button; deleteSelectedKeys also works there. Controls keep ownership.
	scope:track(stopLayer.InputBegan:Connect(function(event: InputObject)
		deferEmptySpacePress(stopLayer, event, false)
	end))
	scope:track(root.InputBegan:Connect(function(event: InputObject)
		deferEmptySpacePress(root, event, true)
	end))
	local message = Gui.label(root, {
		Name = "GradientLibraryMessage",
		Text = "",
		Position = UDim2.fromOffset(18, 5),
		Size = UDim2.new(1, -36, 0, 18),
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
	})
	commitFields = function(): boolean
		for _, item in { { box = time, draft = timeDraft }, { box = hex, draft = hexDraft } } do
			if (item.box:IsFocused() or item.draft.lease.pending) and not item.draft.commit() then
				local s = getSession()
				if s then
					s.message = "Correct or cancel the Color Time/Hex edit first."
					s:emit()
				end
				return false
			end
			item.draft.cancel()
			item.box:ReleaseFocus(false)
		end
		return true
	end
	local function apply(points: { Types.ColorPoint }): boolean
		if picker.frame.Visible or not commitFields() then
			return false
		end
		local s = getSession()
		if not s or not s:isEditable() then
			return false
		end
		local beforeDocId = s.document.id
		local ok = perform({ kind = "Replace", preset = Gradient.document(points, s.definition, Store.id) })
		if ok then
			Chroma.forgetDocument(beforeDocId)
			s:select({}, nil)
		end
		return ok
	end
	local shelf = Shelf.new(root, scope, input, pluginInstance, getSession, apply, function()
		return not picker.frame.Visible and commitFields()
	end, message, hint, layoutPort)
	closeShelf = shelf.close
	actionGeneration = shelf.getGeneration
	local laidOutWidth, laidOutY = -1, -1
	local function fitInspector()
		local width = PanelScale.logicalSize(root).X
		if width == laidOutWidth and inspectorTop == laidOutY then
			return
		end
		laidOutWidth, laidOutY = width, inspectorTop
		selectedHint.Position = UDim2.fromOffset(12, inspectorTop + 8)
		selectedHint.TextWrapped = true
		local stacked = width < 250
		local timeY = inspectorTop + (if stacked then 17 else 0)
		local colorY = inspectorTop + (if stacked then 64 else 28)
		local left = if stacked then 12 else 50
		timeLabel.Position, colorLabel.Position =
			UDim2.fromOffset(12, inspectorTop), UDim2.fromOffset(12, if stacked then colorY - 17 else colorY)
		timeLabel.Size, colorLabel.Size =
			UDim2.fromOffset(26, if stacked then 16 else 26), UDim2.fromOffset(28, if stacked then 16 else 26)
		time.Position, time.Size =
			UDim2.fromOffset(left, timeY),
			UDim2.fromOffset(math.max(1, math.min(116, width - (if stacked then 52 else 130))), 26)
		stopTitle.Position = if stacked
			then UDim2.new(1, -45, 0, inspectorTop - 5)
			else UDim2.fromOffset(174, inspectorTop)
		stopTitle.Size = UDim2.fromOffset(if stacked then 33 else 36, 26)
		stopTitle.TextXAlignment = if stacked then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left
		remove.Position = UDim2.new(1, -38, 0, timeY)
		local swatchWidth = if stacked then math.max(1, width - 24) else 146
		local chipWidth = math.clamp(math.floor(swatchWidth * 0.42), 1, 60)
		swatch.Position, swatch.Size = UDim2.fromOffset(left, colorY), UDim2.fromOffset(swatchWidth, 26)
		chip.Size = UDim2.fromOffset(chipWidth, 20)
		hex.Position, hex.Size =
			UDim2.fromOffset(chipWidth + 10, 0),
			UDim2.fromOffset(math.max(1, swatchWidth - chipWidth - 14), 26)
		local shelfTop = colorY + 28
		shelf.root.Position, shelf.root.Size = UDim2.fromOffset(0, shelfTop), UDim2.new(1, 0, 1, -shelfTop)
	end
	local function renderStops(keys: { Types.Key }, session: Session.Session, width: number?)
		stopStrip.render(
			keys,
			markers,
			session.selection,
			session.activeId,
			input.active and (input.activeSurface == stopLayer or input.activeSurface == root),
			session,
			width
		)
	end
	rampLayout = RampResize.new(root, ramp, overlay, scope, input, function(rect, custom, fromGesture)
		local bottom = rect.y + rect.height
		local positioned = if custom
			then UDim2.fromOffset(rect.x + rect.width / 2, rect.y)
			else defaultPosition
		local extent = if custom then UDim2.fromOffset(rect.width, rect.height) else defaultSize
		if ramp.Position ~= positioned or ramp.Size ~= extent then
			ramp.Position, ramp.Size = positioned, extent
			stopTop, inspectorTop = bottom, bottom + 31
			stopLayer.Position = if custom
				then UDim2.fromOffset(rect.x + rect.width / 2, stopTop)
				else UDim2.new(0.5, 0, 0, stopTop)
			stopLayer.Size = if custom
				then UDim2.fromOffset(rect.width + 20, 26)
				else UDim2.new(1, 20 - 2 * rampInset, 0, 26)
			for i, label in timeLabels do
				local t = (i - 1) / 10
				label.Position = if custom
					then UDim2.fromOffset(rect.x + rect.width * t, rect.y - 19)
					else defaultTick(t)
			end
			local extra = math.max(0, bottom - defaultBottom)
			if contentExtra ~= extra then
				contentExtra = extra
				fitColor()
			end
			fitInspector()
		end
		local source, session = paintedSource, renderedSession
		if fromGesture and source and source.kind == "ColorGradient" and session then
			renderStops(source.channels.r.keys, session, if custom then extent.X.Offset else rect.width)
		end
	end, rampPort)
	render = function()
		if not root.Visible then
			return
		end
		local ink = axisColor()
		if ink ~= axisInk then
			axisInk = ink
			for _, label in timeLabels do
				Gui.paint(label, "TextColor3", ink)
			end
		end
		if hint and picker.palette then
			Help.apply(picker.palette.trash, {
				title = "Saved colors",
				paragraphs = {},
				width = 260,
				rows = {
					{ combo = "Click", result = "Clear the selected saved color" },
					{ combo = "Drag a slot here", result = "Delete it" },
					{
						combo = Help.combo("clearColors", input.mouseSettings),
						result = "Clear all saved colors",
					},
				},
			})
		end
		local s, k = active()
		if timeOwner and timeOwner ~= s then
			local previous, token = timeOwner, timeToken
			timeOwner, timeToken, timeKey = nil, nil, nil
			if previous.operation and previous.operation.token == token then
				previous:cancel()
			end
		end
		if s and (selectFirst or (s ~= renderedSession and not k)) then
			local first = s.document.source.channels.r.keys[1]
			if first then
				selectFirst = false
				s:select({ [first.id] = true }, first.id)
				k = first
			end
		end
		rampLayout.render()
		fitInspector()
		local selected = k ~= nil
		selectedHint.Visible = not selected
		selectedHint.Text = if s
			then "Click a point to edit it. "
				.. Help.combo("addStop", input.mouseSettings)
				.. " or double-click adds one."
			else "Select an emitter to edit its gradient."
		local inspectorObjects: { GuiObject } = { time, timeLabel, colorLabel, swatch, stopTitle, remove }
		for _, object in inspectorObjects do
			object.Visible = selected
		end
		if s and k then
			local points = s.document.source.channels.r.keys
			stopTitle.Text = "P" .. (table.find(points, k) or 1)
			local color = Gradient.at(s.document.source, table.find(points, k) or 1)
			remove.Active = s:isEditable() and #points > 1
			remove.Interactable = remove.Active
			local pointColor = Color3.new(color.r, color.g, color.b)
			Gui.paint(chip, "BackgroundColor3", pointColor)
			Icons.color(removeOutline, if remove.Active then Gui.colors.text else Gui.colors.muted)
			Icons.color(removeMinus, if remove.Active then removeTint(pointColor) else Gui.colors.muted)
			swatch.Active, swatch.Interactable = s:isEditable(), s:isEditable()
			time.TextEditable, hex.TextEditable = s:isEditable(), s:isEditable()
		end
		shelf.render()
		renderedSession = s
		if
			picker.frame.Visible
			and (
				s ~= pickerOwner
				or not s
				or s.epoch ~= pickerEpoch
				or (pickerToken ~= nil and (not s.operation or s.operation.token ~= pickerToken))
			)
		then
			picker.close(true)
		end
		if not s then
			paintedSource = nil
			stopStrip.render({}, markers, {}, nil, false, nil, nil)
			for _, m in markers do
				m.Visible = false
			end
			for _, seg in segments do
				seg.frame.Visible = false
			end
			return
		end
		local source = s.document.source
		local sourceChanged = source ~= paintedSource
		local keys = source.channels.r.keys
		while #markers < #keys do
			local button = Gui.button(stopLayer, "", {
				Name = "ColorStop",
				Size = UDim2.fromOffset(20, 20),
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 0),
				ZIndex = 8,
			})
			button:SetAttribute("PFXOwnHoverStroke", true)
			local visual = Gui.button(button, "", {
				Name = "Visual",
				Size = UDim2.fromOffset(14, 20),
				Position = UDim2.fromScale(0.5, 0),
				AnchorPoint = Vector2.new(0.5, 0),
				Active = false,
				Interactable = false,
				AutoButtonColor = false,
				ZIndex = 8,
			})
			local registry = require(script.Parent.Parent.editor.CommandRegistry).of(visual)
			if registry then
				registry:exclude(button, "Color stop", "Drag")
				registry:exclude(visual, "Color stop", "Drag")
			end
			visual:SetAttribute("PFXUserColor", true)
			local stroke = Gui.stroke(visual, Gui.tint("text", Gui.colors.text), 1)
			stroke.Name = "StopStroke"
			stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
			local hovered, accented, selectedStop = false, false, false
			local function paint(nextHover: boolean?, keyId: string?)
				if nextHover ~= nil then
					hovered = nextHover
				end
				local id = keyId or button:GetAttribute("KeyId")
				local isSelected = renderedSession ~= nil
					and type(id) == "string"
					and renderedSession.selection[id] == true
				local wanted = isSelected or hovered
				if wanted ~= accented then
					accented = wanted
					Gui.paint(
						stroke,
						"Color",
						if accented
							then Gui.tint("accent", Gui.colors.accent)
							else Gui.tint("text", Gui.colors.text)
					)
				end
				if isSelected ~= selectedStop then
					selectedStop = isSelected
					stroke.Thickness = if isSelected then 1.5 else 1
				end
			end
			require(script.Parent.Tooltip).gestures(button, "Stop", "Color stop", scope, paint)
			table.insert(markerPaint, paint)
			table.insert(markers, button)
			brightness(button, button)
			scope:track(button.InputBegan:Connect(function(event)
				press(button, event)
			end))
		end
		while #segments < #keys + 1 do
			local strip =
				Gui.frame(ramp, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Gui.colors.white })
			strip:SetAttribute("PFXUserColor", true)
			local gradient = Instance.new("UIGradient")
			gradient.Parent = strip
			table.insert(segments, { frame = strip, gradient = gradient })
		end
		for i, m in markers do
			if sourceChanged then
				m.Visible = i <= #keys
				if m.Visible then
					local key = keys[i]
					if m:GetAttribute("KeyId") ~= key.id then
						m:SetAttribute("KeyId", key.id)
					end
					local p = Gradient.at(source, i)
					local color = Color3.new(p.r, p.g, p.b)
					stopColors[i] = color
					local visual = m:FindFirstChild("Visual") :: TextButton
					Gui.paint(visual, "BackgroundColor3", color)
				end
			end
			if i <= #keys then
				markerPaint[i](nil, keys[i].id)
			end
		end
		renderStops(keys, s)
		-- Selection, playback and layout updates keep the same authored source.
		-- Rebuild the authored colors only when the editor replaces that source.
		if sourceChanged then
			for i, seg in segments do
				seg.frame.Visible = i <= #keys + 1
				if not seg.frame.Visible then
					continue
				end
				local a = if i == 1 then 0 else keys[i - 1].t
				local b = if i > #keys then 1 else keys[i].t
				local left, right: Color3
				if a == b then
					-- Coincident stops retain their exact right/left hard-step sides.
					local first = Gradient.evaluate(source, a, "right")
					local last = Gradient.evaluate(source, b, "left")
					left, right = Color3.new(first.r, first.g, first.b), Color3.new(last.r, last.g, last.b)
				else
					-- A positive linear interval starts at the last stop at a and
					-- ends at the first at b. Outer intervals extend the endpoint.
					left = stopColors[math.max(1, i - 1)]
					right = stopColors[math.min(#keys, i)]
				end
				seg.frame.Position = UDim2.fromScale(a, 0)
				seg.frame.Size = UDim2.fromScale(b - a, 1)
				if seg.left ~= left or seg.right ~= right then
					seg.gradient.Color = ColorSequence.new(left, right)
					seg.left, seg.right = left, right
				end
			end
			paintedSource = source
		end
		if not time:IsFocused() and not timeDraft.editing() and not timeDraft.retain() then
			time.Text = if k then Gui.number(k.t) else "--"
		end
		if not hex:IsFocused() and not hexDraft.editing() and not hexDraft.retain() then
			local p = if k then Gradient.at(s.document.source, table.find(keys, k) or 1) else nil
			hex.Text = if p then "#" .. Color3.new(p.r, p.g, p.b):ToHex() else "--"
		end
	end
	return {
		typing = function()
			return time:IsFocused() or hex:IsFocused() or picker.typing() or shelf.typing()
		end,
		root = root,
		setVisible = function(visible: boolean)
			if visible and not root.Visible then
				selectFirst = true
			end
			if not visible then
				rampLayout.close()
			end
			root.Visible = visible
			fitColor()
		end,
		message = message,
		timeDraft = timeDraft,
		hexDraft = hexDraft,
		render = render,
		picker = picker,
		closePicker = function(cancel: boolean?, force: boolean?)
			rampLayout.close()
			shelf.close()
			picker.close(cancel ~= false, force)
		end,
		commitDrafts = commitFields,
		settlePickerHistory = settlePickerHistory,
		syncPickerHistory = syncPickerHistory,
		markers = markers,
		scrollStops = stopStrip.scroll,
		library = shelf.getRecords(),
		applyPreset = apply,
		applyBuiltin = shelf.applyBuiltin,
		shelf = shelf,
		controls = {
			swatchAction = swatchAction,
			deleteAction = deleteAction,
			time = time,
			color = swatch,
			hex = hex,
			deleteStop = remove,
			deleteStopOutline = removeOutline,
			deleteStopMinus = removeMinus,
			stopHint = selectedHint,
			categories = shelf.categories,
			variants = shelf.variants,
			mine = shelf.rows,
			openPicker = openPicker,
			pressRamp = pressRamp,
			pressEmpty = function(event: InputObject)
				deferEmptySpacePress(root, event, true)
			end,
			resize = rampLayout,
			pressMarker = press,
			timeNumeric = timeNumeric,
			pointTitle = stopTitle,
		},
		reset = function()
			return apply(Builtins.white)
		end,
		openPicker = openPicker,
		time = time,
		hex = hex,
	}
end
return View
