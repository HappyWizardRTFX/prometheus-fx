--!strict
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local FavoriteCodec = require(script.Parent.Parent.editor.QuickFavoriteCodec)
local PanelScale = require(script.Parent.PanelScale)
local SingleActionMenu = require(script.Parent.SingleActionMenu)
local Confirm = require(script.Parent.ConfirmDialog)
local Types = require(script.Parent.Parent.Shared.Types)
local Presets = require(script.Parent.Parent.editor.Presets)
local Library = require(script.Parent.Parent.editor.CurveLibrary)
local Read = require(script.Parent.Parent.studio.SettingsRead)
local CurvePreset = require(script.Parent.Parent.editor.CurvePreset)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Draft = require(script.Parent.TextDraft)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Action = require(script.Parent.ActionLease)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Placement = require(script.Parent.PopoverPlacement)
local Thumbnail = require(script.Parent.CurveThumbnail)
local Row = {}
export type Ports = {
	read: () -> (string?, string?),
	patch: (string, string, (() -> boolean)?) -> (boolean, string?),
	context: () -> Draft.Context?,
	generation: () -> number,
	getSession: () -> Session.Session?,
	definition: () -> Types.PropertyDefinition,
	settle: () -> boolean,
	apply: (string, boolean?) -> boolean,
	available: () -> boolean,
	message: (string) -> (),
	record: ((string, string, string) -> () -> boolean)?,
	createThumbnail: ((buffer) -> EditableImage)?,
}
function Row.new(view: any, overlays: Frame, input: Input.Input, scope: Scope.Scope, ports: Ports)
	local list: ScrollingFrame = view.templateRoot
	local dialog = Confirm.get(input)
	local model = Library.defaults()
	local wire, generation, busy, closed = "", 0, false, false
	local shownWire, menuGeneration = "", 0
	local readable = false
	local rowError: string? = nil
	local actions: { [string]: any } = {}
	local bound: { [TextButton]: boolean } = {}
	local buttonActions: { [TextButton]: any } = {}
	local thumbnail = Thumbnail.new(scope, ports.createThumbnail)
	local thumbnailTask: thread? = nil
	local thumbnailsAgain = false
	local menuContext: Draft.Context? = nil
	local menuAction: (() -> boolean)? = nil
	local menuAnchor = Vector2.zero
	local undoBefore: string? = nil
	local undoExpected: string? = nil
	local undoTask: thread? = nil
	local sharedUndo: (() -> boolean)? = nil
	local drag: any = nil
	local rebuild: () -> ()
	local refreshImages: () -> ()
	local press: (TextButton?, InputObject) -> ()
	local shield = Gui.frame(overlays, {
		Name = "CurveRowShield",
		Size = UDim2.fromScale(1, 1),
		InputSink = Enum.InputSink.All,
		BackgroundTransparency = 1,
		Active = true,
		Visible = false,
		ZIndex = 68,
	})
	local menu = Gui.frame(shield, {
		Name = "CurveRowMenu",
		Size = UDim2.fromOffset(196, SingleActionMenu.height),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 69,
	})
	Gui.corner(menu, 6)
	Gui.stroke(menu, Gui.tint("border", Gui.colors.border))
	local choice = Gui.button(menu, "", {
		Name = "Action",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		TextSize = 12,
		ZIndex = 70,
	})
	SingleActionMenu.bind(menu, choice, scope, function()
		return true
	end)
	choice:SetAttribute("HintOnly", true)
	view.hint(choice, "Curve library action")
	input:addModal(shield, menu)
	local toast = Gui.frame(view.noticeHost, {
		Name = "CurveRowToast",
		Visible = false,
		Size = UDim2.fromOffset(240, 24),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		ZIndex = 65,
	})
	Gui.corner(toast, 5)
	local toastText = Gui.label(toast, {
		Name = "Message",
		Size = UDim2.new(1, -58, 1, 0),
		TextSize = 11,
		TextColor3 = Gui.colors.onAccent,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 66,
	})
	local undoButton = Gui.button(toast, "Undo", {
		Name = "Undo",
		Size = UDim2.fromOffset(48, 18),
		Position = UDim2.fromOffset(188, 3),
		BackgroundColor3 = Gui.tint("onAccent", Gui.colors.onAccent),
		BackgroundTransparency = 0.82,
		TextColor3 = Gui.colors.onAccent,
		Font = Enum.Font.GothamBold,
		Feedback = false,
		TextSize = 11,
		ZIndex = 66,
	})
	undoButton.TextSize = 11
	local undoCorner = undoButton:FindFirstChildOfClass("UICorner")
	if undoCorner then
		undoCorner.CornerRadius = UDim.new(0, 4)
	end
	require(script.Parent.ButtonFeedback).attach(undoButton, scope)
	local ghost = Gui.frame(overlays, {
		Name = "CurveRowGhost",
		Visible = false,
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		ZIndex = 63,
	})
	local marker = Gui.frame(list, {
		Name = "InsertionMarker",
		Visible = false,
		Size = UDim2.fromOffset(2, 24),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		ZIndex = 64,
	})
	local function current(old: Draft.Context?): boolean
		local actual = ports.context()
		return not closed
			and not scope.destroyed
			and old ~= nil
			and actual ~= nil
			and old.owner == actual.owner
			and old.epoch == actual.epoch
			and old.revision == actual.revision
			and old.keyId == actual.keyId
			and not (old.owner and old.owner.closed)
	end
	local function closeMenu()
		if shield.Visible then
			menuGeneration += 1
		end
		shield.Visible, menuContext, menuAction = false, nil, nil
	end
	local function dismissMenu(event: InputObject): boolean
		if not shield.Visible or not Input.isPress(event.UserInputType) or input:inside(menu) then
			return false
		end
		if input:claimPress(event) then
			input:blockPress(event)
			closeMenu()
		end
		return true
	end
	scope:track(shield.InputBegan:Connect(dismissMenu))
	local function clearGhost()
		ghost.Visible, marker.Visible = false, false
		for _, child in ghost:GetChildren() do
			child:Destroy()
		end
	end
	local collapseTask: thread? = nil
	local function clearUndo(immediate: boolean?)
		if undoTask then
			pcall(task.cancel, undoTask)
			undoTask = nil
		end
		undoBefore, undoExpected, toast.Visible = nil, nil, false
		sharedUndo = nil
		if immediate then
			if collapseTask then
				pcall(task.cancel, collapseTask)
				collapseTask = nil
			end
			view.root:SetAttribute("CurveNotice", false)
		elseif not collapseTask then
			-- Hide now, but keep the graph geometry stable for the dismissing
			-- press and its capture, regardless of handler delivery order.
			collapseTask = task.defer(function()
				repeat
					game:GetService("RunService").Heartbeat:Wait()
				until closed or scope.destroyed or not input.active
				collapseTask = nil
				if not closed and not scope.destroyed and not toast.Visible then
					view.root:SetAttribute("CurveNotice", false)
				end
			end)
		end
	end
	local function placeToast()
		local available = math.max(0, PanelScale.logicalSize(view.root).X - 20)
		local textWidth =
			game:GetService("TextService")
				:GetTextSize(toastText.Text, toastText.TextSize, toastText.Font, Vector2.new(10000, 24)).X
		local width = math.min(available, math.ceil(textWidth) + 70)
		local labelWidth = math.max(0, width - 68)
		toast.Size = UDim2.fromOffset(width, 24)
		toastText.Position, toastText.Size = UDim2.fromOffset(8, 0), UDim2.fromOffset(labelWidth, 24)
		undoButton.Position = UDim2.fromOffset(16 + labelWidth, 3)
	end
	local function activity(event: InputObject)
		if
			toast.Visible
			and not (event.UserInputType == Enum.UserInputType.MouseButton1 and input:inside(undoButton))
		then
			clearUndo()
		end
	end
	local function read(): boolean
		local latest, problem = ports.read()
		local decoded, invalid = Library.decode(latest)
		readable, rowError = decoded ~= nil, problem or invalid
		if decoded then
			wire, model = latest :: string, decoded
		end
		return readable
	end
	local function change(
		nextModel: Library.Model,
		message: string,
		oldContext: Draft.Context?,
		offerUndo: boolean?
	): boolean
		if busy or not readable or not current(oldContext) then
			return false
		end
		if Read.equal(nextModel, model) then
			return true
		end
		local desired, problem = Library.encode(nextModel)
		if not desired then
			ports.message(problem or "Could not prepare curve library")
			return false
		end
		if desired == wire then
			return true
		end
		local before, epoch = wire, generation
		busy = true
		ports.message("Saving curve library...")
		local ok, failed = ports.patch(before, desired, function()
			return current(oldContext) and generation == epoch
		end)
		busy = false
		if not ok then
			ports.message(failed or "Curve library was not saved")
			return false
		end
		wire, model = desired, nextModel
		clearUndo()
		if ports.record then
			sharedUndo =
				ports.record(if message == "Curve moved" then "Move curve tab" else message, before, desired)
		end
		if offerUndo ~= false then
			undoBefore, undoExpected = before, desired
			toastText.Text, toast.Visible = message, true
			view.root:SetAttribute("CurveNotice", true)
			placeToast()
			undoTask = task.delay(2.5, function()
				undoTask = nil
				clearUndo()
			end)
		end
		ports.message(if offerUndo == false then message else "")
		rebuild()
		return true
	end
	local function makeData(): (CurvePreset.Data?, string?)
		local s = ports.getSession()
		if not ports.available() or not s or not s:isEditable() or not ports.settle() then
			return nil, "Open an editable numeric curve first"
		end
		if s ~= ports.getSession() then
			return nil, "The edited emitter changed"
		end
		if s.ending then
			s:settle()
		end
		return CurvePreset.capture(s.document, ports.definition())
	end
	local function duplicate(data: CurvePreset.Data): string?
		local id = Library.duplicate(model, data)
		if id then
			return id
		end
		local canonical = CurvePreset.canonical(data)
		for _, builtin in model.order do
			if Presets.describe(builtin) then
				local doc = Presets.makeId(builtin, ports.definition())
				local captured = if doc then CurvePreset.capture(doc, ports.definition()) else nil
				if captured and CurvePreset.canonical(captured) == canonical then
					return builtin
				end
			end
		end
		return nil
	end
	local function reveal(id: string)
		for _, button in view.templates do
			if button:GetAttribute("PresetId") == id then
				PanelScale.setCanvasPosition(
					list,
					Vector2.new(
						0,
						math.clamp(
							button.Position.Y.Offset,
							0,
							math.max(0, list.CanvasSize.Y.Offset - PanelScale.logicalSize(list).Y)
						)
					)
				)
				break
			end
		end
	end
	local function save(): boolean
		local data, problem = makeData()
		if not data then
			ports.message(problem or "Cannot save this curve")
			return false
		end
		local context = ports.context()
		if not read() or not current(context) then
			ports.message(rowError or "The edited emitter changed")
			return false
		end
		if duplicate(data) then
			ports.message("Already in the row")
			return false
		end
		local nextModel = Library.copy(model)
		local id, invalid = Library.append(nextModel, data)
		if not id then
			ports.message(invalid or "Cannot save curve")
			return false
		end
		local ok = change(nextModel, 'Saved "' .. nextModel.records[id].name .. '"', context)
		if ok then
			reveal(id)
		end
		return ok
	end
	local function remove(id: string): boolean
		local context = ports.context()
		if not read() or not current(context) then
			ports.message(rowError or "Curve context changed")
			return false
		end
		local entry = Presets.describe(id) or model.records[id]
		if not entry then
			return false
		end
		local nextModel = Library.copy(model)
		if not Library.remove(nextModel, id) then
			return false
		end
		return change(nextModel, 'Removed "' .. entry.name .. '"', context)
	end
	local function restore(): boolean
		local context = ports.context()
		if not read() or not current(context) then
			ports.message(rowError or "Curve context changed")
			return false
		end
		local nextModel = Library.copy(model)
		Library.restore(nextModel)
		return change(nextModel, "Default curves restored", context)
	end
	local function undo(): boolean
		if sharedUndo then
			local ok = sharedUndo()
			if ok then
				clearUndo()
			end
			return ok
		end
		local before, expected = undoBefore, undoExpected
		if busy or not before or not expected then
			return false
		end
		busy = true
		local ok, problem = ports.patch(expected, before, function()
			return not closed
		end)
		busy = false
		if not ok then
			ports.message(problem or "Curve library Undo was not saved")
			return false
		end
		clearUndo()
		if not read() then
			ports.message(rowError or "Curve library is unavailable")
			return false
		end
		rebuild()
		ports.message("")
		return true
	end
	local function placeMenu()
		if PanelScale.logicalSize(overlays).X < 56 or PanelScale.logicalSize(overlays).Y < 36 then
			closeMenu()
			return
		end
		local rect = Placement.calculate(
			PanelScale.logicalSize(overlays),
			{ x = menuAnchor.X, y = menuAnchor.Y, width = 0, height = 0 },
			Vector2.new(SingleActionMenu.width(choice), SingleActionMenu.height)
		)
		menu.Position, menu.Size = UDim2.fromOffset(rect.x, rect.y), UDim2.fromOffset(rect.width, rect.height)
	end
	local function openMenu(kind: string, id: string?)
		if busy or not ports.available() or not ports.settle() then
			return
		end
		local context = ports.context()
		if not read() or not current(context) then
			ports.message(rowError or "Curve library is unavailable")
			return
		end
		local label, action, enabled, reason =
			"Restore default curves", restore, true, "Restore built-ins; keep saved curves"
		if kind == "Save" then
			label, action = "Save curve", save
			local data, problem = makeData()
			enabled, reason = data ~= nil, problem or "Save the current Value curve"
			if data and duplicate(data) then
				enabled, reason = false, "Already in the row"
			elseif Library.count(model) >= Library.limit then
				enabled, reason = false, "At most 64 custom curves can be saved"
			end
		elseif kind == "Remove" and id then
			label, action = "Remove", function()
				return remove(id)
			end
		end
		if kind == "Remove" or kind == "Restore" then
			local mutate, expected = action, wire
			local entry = if id then Presets.describe(id) or model.records[id] else nil
			local deleting = kind == "Remove"
			action = function()
				return dialog.show(
					list,
					if deleting then "Delete this curve?" else "Restore the default curves?",
					if deleting
						then 'Remove "' .. (if entry then entry.name else "this curve") .. '" from the curve row.'
						else "Return built-in curves to their original order. Your saved curves stay in the row.",
					if deleting then "Delete curve" else "Restore curves",
					function(accepted)
						if not accepted then
							return true
						end
						if not read() or wire ~= expected then
							ports.message("The curve library changed. Reopen the action.")
							return false
						end
						return mutate()
					end,
					choice
				)
			end
		end
		menuGeneration += 1
		menuContext, menuAction = ports.context(), action
		choice.Text, choice.Active = label, enabled
		Gui.paint(choice, "TextColor3", if enabled then Gui.colors.text else Gui.colors.muted)
		choice:SetAttribute("Hint", reason)
		menuAnchor = input:position(overlays)
		shield.Visible = true
		placeMenu()
	end
	local menuLease = Action.bind(choice, scope, input, function()
		return menuContext
	end, function()
		return generation + menuGeneration
	end, function()
		return current(menuContext)
	end, function()
		local action = menuAction
		if not current(menuContext) or not action then
			closeMenu()
			return false
		end
		closeMenu()
		return action()
	end)
	local function slot(point: Vector2): number
		local columns = math.max(1, list:GetAttribute("Columns") :: number? or 1)
		local pitch = list:GetAttribute("Pitch") :: number? or 28
		return math.clamp(
			math.floor((point.Y + PanelScale.canvasPosition(list).Y) / pitch) * columns
				+ math.floor((point.X + pitch / 2) / pitch)
				+ 1,
			1,
			#model.order + 1
		)
	end
	local function move(point: Vector2, delta: Vector2, dt: number)
		local state = drag
		if not state then
			return
		end
		if state.generation ~= generation or not current(state.context) then
			input:finish(true)
			return
		end
		state.moved = state.moved or delta.Magnitude > 4
		if not state.moved or not state.id then
			return
		end
		if #ghost:GetChildren() == 0 then
			local copy = state.button:Clone()
			copy.Position, copy.Size, copy.ZIndex = UDim2.new(), UDim2.fromScale(1, 1), 63
			copy.Active, copy.Interactable = false, false
			for _, child in copy:GetDescendants() do
				if child:IsA("GuiObject") then
					child.ZIndex = 64
				end
			end
			copy.Parent = ghost
		end
		ghost.Visible = true
		local p = input:position(overlays)
		ghost.Position = UDim2.fromOffset(p.X + 8, p.Y + 8)
		local inside = point.X >= 0
			and point.Y >= 0
			and point.X <= PanelScale.logicalSize(list).X
			and point.Y <= PanelScale.logicalSize(list).Y
		marker.Visible = inside
		if not inside then
			return
		end
		local direction = if point.Y < 12
			then -1
			else if point.Y > PanelScale.logicalSize(list).Y - 12 then 1 else 0
		PanelScale.setCanvasPosition(
			list,
			Vector2.new(
				0,
				math.clamp(
					PanelScale.canvasPosition(list).Y + direction * 140 * dt,
					0,
					math.max(0, list.CanvasSize.Y.Offset - PanelScale.logicalSize(list).Y)
				)
			)
		)
		state.slot = slot(point)
		local columns = math.max(1, list:GetAttribute("Columns") :: number? or 1)
		local pitch = list:GetAttribute("Pitch") :: number? or 28
		marker.Position = UDim2.fromOffset(
			((state.slot - 1) % columns) * pitch,
			math.floor((state.slot - 1) / columns) * pitch + (pitch - 24) / 2
		)
	end
	local function blankHeader(): boolean
		if
			not view.root.Visible
			or view.root:GetAttribute("ColorGradient") == true
			or not view.tools[1].Visible
			or not input:inside(view.toolbar)
		then
			return false
		end
		if list.Visible and input:inside(list) then
			for _, button in view.templates do
				if button.Visible and input:inside(button) then
					return false
				end
			end
		end
		for _, button in view.tools do
			if button.Visible and input:inside(button) then
				return false
			end
		end
		local more = view.overflow.presetsMore
		return not input:inside(view.settings) and not (more.Visible and input:inside(more))
	end
	local function finish(cancel: boolean)
		local state = drag
		drag = nil
		clearGhost()
		if not state or cancel or state.generation ~= generation or not current(state.context) then
			return
		end
		local point = input:position(list)
		local moved = state.moved or (point - state.start).Magnitude > 4
		if not moved and state.canClick then
			if state.id and input:inside(state.button) then
				openMenu("Remove", state.id)
			elseif not state.id and blankHeader() then
				openMenu("Restore")
			end
			return
		end
		if not state.canSort or not moved or not state.id or not input:inside(list) then
			return
		end
		local from = table.find(model.order, state.id)
		if not from then
			return
		end
		local nextModel, destination = Library.copy(model), slot(point)
		table.remove(nextModel.order, from)
		if destination > from then
			destination -= 1
		end
		table.insert(nextModel.order, math.clamp(destination, 1, #nextModel.order + 1), state.id)
		change(nextModel, "Curve moved", state.context)
	end
	press = function(button: TextButton?, event: InputObject)
		local saveGesture = not button and input:matches("presetMenu", event, nil, list)
		local removeGesture = button ~= nil and input:matches("removePreset", event, nil, button)
		local restoreGesture = not button and input:matches("restorePresets", event, nil, list)
		local sort = button ~= nil and input:matches("sortPresets", event, "drag", button)
		if
			(not saveGesture and not removeGesture and not restoreGesture and not sort)
			or not ports.available()
			or input:isBlocked(event, button or list)
			or (input.active and input.state ~= "Wheel")
			or not ports.settle()
		then
			return
		end
		if not input:claimPress(event) then
			return
		end
		if saveGesture then
			openMenu("Save")
			return
		end
		closeMenu()
		local context = ports.context()
		if not read() or not current(context) then
			ports.message(rowError or "Curve library is unavailable")
			return
		end
		input:begin(event, list, move, finish, true, nil, true)
		drag = {
			id = if button then button:GetAttribute("PresetId") else nil,
			button = button,
			start = input:position(list),
			context = context,
			generation = generation,
			moved = false,
			canClick = removeGesture or restoreGesture,
			canSort = sort,
		}
	end
	local function clearImages()
		thumbnailsAgain = false
		if thumbnailTask then
			pcall(task.cancel, thumbnailTask)
			thumbnailTask = nil
		end
		for _, button in view.templates do
			if model.records[button:GetAttribute("PresetId") :: string] then
				for _, name in { "CurveThumbnail", "PresetCustomIcon" } do
					local icon = button:FindFirstChild(name)
					if icon then
						icon:Destroy()
					end
				end
			end
		end
		thumbnail.retain({})
	end
	local function visible(): boolean
		if
			closed
			or scope.destroyed
			or not input.widget.Enabled
			or PanelScale.logicalSize(list).X <= 0
			or PanelScale.logicalSize(list).Y <= 0
		then
			return false
		end
		local ancestor: Instance? = list
		while ancestor do
			if ancestor:IsA("GuiObject") and not ancestor.Visible then
				return false
			end
			ancestor = ancestor.Parent
		end
		return true
	end
	refreshImages = function()
		if not visible() then
			clearImages()
			return
		end
		-- Keep approved artwork present while the curve-specific image loads.
		-- Editing availability (e.g. Settings) does not hide a visible library.
		for _, button in view.templates do
			local y = button.Position.Y.Offset - PanelScale.canvasPosition(list).Y
			if
				model.records[button:GetAttribute("PresetId") :: string]
				and y >= -28
				and y <= PanelScale.logicalSize(list).Y + 28
				and not button:FindFirstChild("CurveThumbnail")
				and not button:FindFirstChild("PresetCustomIcon")
			then
				Icons.scale(Icons.mount(button, "PresetCustom", Gui.colors.muted, 22), 0.9)
			end
		end
		if thumbnailTask then
			thumbnailsAgain = true
			return
		end
		thumbnailsAgain = false
		local token = generation
		thumbnailTask = task.defer(function()
			for _, button in view.templates do
				if closed or token ~= generation or not visible() then
					break
				end
				local id = button:GetAttribute("PresetId") :: string
				local record = model.records[id]
				local y = button.Position.Y.Offset - PanelScale.canvasPosition(list).Y
				if
					record
					and y >= -28
					and y <= PanelScale.logicalSize(list).Y + 28
					and not button:FindFirstChild("CurveThumbnail")
				then
					local dataKey = CurvePreset.canonical(record.data)
					local function valid(): boolean
						return not closed
							and button.Parent == list
							and visible()
							and token == generation
							and button:GetAttribute("CurveDataKey") == dataKey
					end
					local image = thumbnail.mount(button, record.data, Gui.colors.muted, valid)
					if image then
						Icons.scale(image, 0.9)
						local fallback = button:FindFirstChild("PresetCustomIcon")
						if fallback then
							fallback:Destroy()
						end
					end
					game:GetService("RunService").Heartbeat:Wait()
				end
			end
			thumbnailTask = nil
			if thumbnailsAgain then
				thumbnailsAgain = false
				refreshImages()
			end
		end)
	end
	rebuild = function()
		generation += 1
		closeMenu()
		if drag then
			input:finish(true)
		end
		if thumbnailTask then
			pcall(task.cancel, thumbnailTask)
			thumbnailTask = nil
		end
		local entries: { Presets.Entry } = {}
		local retained: { [string]: boolean } = {}
		for _, id in model.order do
			local builtin, record = Presets.describe(id), model.records[id]
			if builtin then
				table.insert(entries, builtin)
			elseif record then
				table.insert(entries, { id = id, name = record.name })
				retained[CurvePreset.canonical(record.data)] = true
			end
		end
		view.syncTemplates(entries)
		shownWire = wire
		thumbnail.retain(retained)
		table.clear(actions)
		for _, button in view.templates do
			local id = button:GetAttribute("PresetId") :: string
			local record = model.records[id]
			if record then
				local dataKey = CurvePreset.canonical(record.data)
				if button:GetAttribute("CurveDataKey") ~= dataKey then
					local old = button:FindFirstChild("CurveThumbnail")
						or button:FindFirstChild("PresetCustomIcon")
					if old then
						old:Destroy()
					end
					button:SetAttribute("CurveDataKey", dataKey)
				end
			end
			Registry.tag(button, FavoriteCodec.curveId(id))
			if not bound[button] then
				bound[button] = true
				local owner: Scope.Scope = view.templateScopes[button]
				require(script.Parent.ButtonFeedback).attach(button, owner).presetHover()
				owner:addCleanup(function()
					bound[button] = nil
					buttonActions[button] = nil
				end)
				actions[id] = Action.bind(button, owner, input, ports.context, function()
					return generation + menuGeneration + ports.generation()
				end, function()
					return ports.available()
						and not shield.Visible
						and not (input.active and input.state ~= "Wheel")
						and ports.settle()
				end, function()
					return ports.apply(id, false)
				end, function()
					return ports.apply(id, true)
				end, function(event)
					input:captureModifiers(event)
					return true
				end, "mirrorPreset")
				button:SetAttribute("CurveRowBound", true)
				owner:track(button.InputBegan:Connect(function(event)
					press(button, event)
				end))
				owner:addCleanup(function()
					actions[id] = nil
				end)
			else
				-- Existing action leases read the live row generation; no reconnect on reorder.
				local existing = button:GetAttribute("PresetId") :: string
				actions[existing] = buttonActions[button]
			end
			buttonActions[button] = actions[id]
		end
		refreshImages()
	end
	-- Semantic button ownership survives reorder; deleted buttons release their scopes.
	local function background(event: InputObject): boolean
		if not blankHeader() then
			return false
		end
		press(nil, event)
		return shield.Visible or drag ~= nil
	end
	scope:track(list.InputBegan:Connect(background))
	scope:track(view.emptyTemplate.InputBegan:Connect(background))
	scope:track(undoButton.Activated:Connect(undo))
	scope:track(list:GetPropertyChangedSignal("CanvasPosition"):Connect(refreshImages))
	scope:track(list:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if drag then
			input:finish(true)
		end
		refreshImages()
	end))
	scope:track(list:GetPropertyChangedSignal("Visible"):Connect(refreshImages))
	scope:track(list.AncestryChanged:Connect(refreshImages))
	scope:track(view.root:GetPropertyChangedSignal("Visible"):Connect(refreshImages))
	scope:track(input.widget:GetPropertyChangedSignal("Enabled"):Connect(refreshImages))
	scope:track(overlays:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if toast.Visible then
			placeToast()
		end
		if shield.Visible then
			placeMenu()
		end
	end))
	scope:addCleanup(function()
		closed = true
		dialog.dismiss(list)
		if drag then
			input:finish(true)
		end
		closeMenu()
		clearUndo(true)
		clearImages()
		clearGhost()
	end)
	read()
	rebuild()
	return {
		actions = actions,
		menu = menu,
		shield = shield,
		choice = choice,
		menuLease = menuLease,
		confirmation = dialog,
		toast = toast,
		undoButton = undoButton,
		activity = activity,
		press = press,
		move = move,
		finish = finish,
		save = save,
		remove = remove,
		restore = restore,
		undo = undo,
		openMenu = openMenu,
		close = function(releaseImages: boolean?)
			dialog.dismiss(list)
			if drag then
				input:finish(true)
			end
			closeMenu()
			clearUndo(true)
			if releaseImages ~= false then
				clearImages()
			end
		end,
		refresh = function()
			if read() then
				rebuild()
			end
		end,
		render = function()
			if shownWire ~= wire then
				rebuild()
			end
			if shield.Visible and not current(menuContext) then
				closeMenu()
			end
			refreshImages()
		end,
		model = function()
			return Library.copy(model)
		end,
		stats = function()
			local result: any = thumbnail.stats()
			result.collapseTask = collapseTask ~= nil
			result.pendingTask, result.undoTask, result.drag, result.menu =
				thumbnailTask ~= nil, undoTask ~= nil, drag ~= nil, shield.Visible
			return result
		end,
		key = function(key: string): boolean
			if key == "Escape" and (shield.Visible or drag ~= nil) then
				if drag then
					input:finish(true)
				end
				closeMenu()
				return true
			end
			return shield.Visible
		end,
		outside = function(event: InputObject): boolean
			if not shield.Visible then
				return background(event)
			end
			return dismissMenu(event)
		end,
		resolve = function(
			id: string,
			preserve: boolean?,
			mirrored: boolean?
		): (Types.Document?, string?, boolean?)
			local record = model.records[id]
			local s = ports.getSession()
			if not record or not s then
				return nil, "Saved curve no longer exists"
			end
			return CurvePreset.apply(
				record.data,
				ports.definition(),
				s:presetSource(preserve),
				preserve,
				mirrored
			)
		end,
	}
end
return Row
