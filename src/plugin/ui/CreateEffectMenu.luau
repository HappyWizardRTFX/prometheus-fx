--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local PanelScale = require(script.Parent.PanelScale)
local SingleActionMenu = require(script.Parent.SingleActionMenu)
local Confirm = require(script.Parent.ConfirmDialog)
local ContentProvider = game:GetService("ContentProvider")
local GuiService = game:GetService("GuiService")
local TextService = game:GetService("TextService")
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Action = require(script.Parent.ActionLease)
local Pointer = require(script.Parent.PointerGeometry)
local Layout = require(script.Parent.EffectPresetLayout)
local Pictures = require(script.Parent.PresetPictures)
local LifeTexture = require(script.Parent.LifeTexture)
local Model = require(script.Parent.Parent.studio.EffectPresets)
local Names = require(script.Parent.Parent.editor.PresetNames)
local Creator = require(script.Parent.Parent.studio.EffectCreator)
local Tokens = require(script.Parent.DesignTokens)
local Help = require(script.Parent.HelpContent)
local Raster = require(script.Parent.ExampleRaster)
local MasterPalette = require(script.Parent.MasterPalette)
local RingView = require(script.Parent.RingMenuView)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local QuickCodec = require(script.Parent.Parent.editor.QuickFavoriteCodec)
local Menu = {}
export type Option = { kind: string, label: string }
export type Config = {
	model: Model.Controller,
	create: (Creator.Kind, string?, string?) -> Model.Result,
	apply: (string, string?) -> Model.Result,
	picturePort: LifeTexture.Port?,
	newMenus: (() -> (string, string))?,
	appearance: Preferences.Settings?,
}
type Item = { id: string, name: string, wire: string?, readonly: boolean, problem: string?, group: number? }
type Row = {
	id: string,
	item: Item,
	scope: Scope.Scope,
	button: TextButton,
	name: TextLabel,
	picture: ImageLabel,
	missing: Frame,
	more: TextButton,
	hover: boolean,
	stroke: UIStroke,
	dot: Frame,
}
type Intent = {
	action: string,
	id: string?,
	wire: string?,
	kind: Creator.Kind,
	epoch: number,
	context: any,
	target: Instance?,
	selection: { Instance },
}
local keys = { "One", "Two", "Three", "Four" }
local phrases = {
	Full = "Part + Attachment + emitter",
	PartEmitter = "Part + emitter",
	AttachmentEmitter = "Attachment + emitter in the selected Part",
	Emitter = "emitter in the selected Part or Attachment",
}
local function corner(object: GuiObject, pixels: number)
	local old = object:FindFirstChildOfClass("UICorner")
	if old then
		old.CornerRadius = UDim.new(0, pixels)
	else
		Gui.corner(object, pixels)
	end
end
local function sameSelection(a: { Instance }, b: { Instance }): boolean
	if #a ~= #b then
		return false
	end
	local members: { [Instance]: boolean } = {}
	for _, object in a do
		members[object] = true
	end
	for _, object in b do
		if not members[object] then
			return false
		end
	end
	return true
end
function Menu.placement(
	size: Vector2,
	anchor: Vector2,
	anchorSize: Vector2,
	height: number
): (Vector2, Vector2)
	local width = math.max(1, math.min(240, size.X - 8))
	local actualHeight = math.max(1, math.min(height, size.Y - 8))
	local maxY = math.max(4, size.Y - actualHeight - 4)
	local above = anchor.Y - actualHeight - 4
	local below = anchor.Y + math.max(28, anchorSize.Y) + 4
	local y = if above >= 4
		then above
		elseif below <= maxY then below
		elseif anchor.Y < size.Y / 2 then maxY
		else 4
	return Vector2.new(math.clamp(anchor.X, 4, math.max(4, size.X - width - 4)), math.clamp(y, 4, maxY)),
		Vector2.new(width, actualHeight)
end
function Menu.new(
	widget: DockWidgetPluginGui,
	rail: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	options: { Option },
	hint: (TextButton, string) -> (),
	available: (string) -> (boolean, string),
	_activate: (string) -> (),
	beforeOpen: () -> (),
	getMode: () -> string,
	setMode: (string) -> (),
	anchor: TextButton?,
	config: Config
)
	local model = config.model
	local host: GuiBase2d = if type(widget) == "table" then (widget :: any).container else widget
	local button: TextButton
	if anchor then
		button = anchor
	else
		local group = Gui.frame(rail, {
			Name = "EffectActions",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 8, 1, -28),
			Size = UDim2.fromOffset(28, 28),
		})
		button = Gui.button(group, "", { Name = "CreateEffect", Size = UDim2.fromOffset(28, 28) })
		button:SetAttribute("PFXOwnHoverStroke", true)
	end
	local glyphs: { [string]: Frame } = {}
	for _, option in options do
		-- New is the approved compact alias of CreateEmitter, at its exact master size.
		local kind = if anchor and option.kind == "Emitter" then "New" else "Create" .. option.kind
		glyphs[option.kind] = Icons.mount(button, kind, Gui.colors.muted, 16)
		if anchor then
			-- Launcher card button: icon on the left, caption after it (B1).
			glyphs[option.kind].Position = UDim2.new(0, 18, 0.5, 0)
		end
	end
	hint(button, "New effect · LMB: menu · RMB: hold, drag, release on a preset · MMB: last preset")
	local shield = Gui.button(host, "", {
		Name = "EffectMenuShield",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = 74,
		AutoButtonColor = false,
		Active = true,
		Selectable = false,
	})
	-- One modal domain includes both siblings: the main list and its row submenu.
	local overlay = Gui.frame(host, {
		Name = "EffectPresetOverlay",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = 75,
		Active = false,
	})
	local frame = Gui.frame(overlay, {
		Name = "CreateEffectMenu",
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Visible = false,
		ZIndex = 75,
		Active = true,
		ClipsDescendants = true,
	})
	Gui.corner(frame, 6)
	local frameStroke = Gui.stroke(frame, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	input:addModal(shield, overlay)
	local body = Gui.scroller(frame, {
		Name = "PresetMenuContent",
		Size = UDim2.fromScale(1, 1),
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 75,
		Active = true,
	})
	local header = Gui.frame(body, {
		Name = "PresetHeader",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(230, 24),
		ZIndex = 76,
	})
	local title = Gui.frame(
		header,
		{ Name = "PresetsTitle", BackgroundTransparency = 1, Size = UDim2.fromOffset(90, 24), ZIndex = 76 }
	)
	local advance = 0
	for index = 1, #"PRESETS" do
		local letter = string.sub("PRESETS", index, index)
		local width = TextService:GetTextSize(letter, 10, Enum.Font.Gotham, Vector2.new(100, 24)).X
		Gui.label(title, {
			Name = "Letter" .. index,
			Text = letter,
			Font = Enum.Font.Gotham,
			TextSize = 10,
			TextColor3 = Gui.colors.muted,
			ZIndex = 76,
			Position = UDim2.fromOffset(advance, 0),
			Size = UDim2.fromOffset(width + 1, 24),
		})
		advance += width + 8 * 0.08
	end
	local search = Gui.textbox(header, {
		Name = "SearchPresets",
		Text = "",
		PlaceholderText = "Search presets",
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		RichText = false,
		ZIndex = 76,
		Visible = false,
		ClearTextOnFocus = false,
	})
	corner(search, 4)
	local searchPad = Instance.new("UIPadding")
	searchPad.PaddingLeft, searchPad.PaddingRight, searchPad.Parent = UDim.new(0, 6), UDim.new(0, 6), search
	local plus = Gui.button(header, "", {
		Name = "SaveEmitterPreset",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		ZIndex = 77,
		AutoButtonColor = false,
	})
	corner(plus, 4)
	local plusVisual = Gui.frame(plus, {
		Name = "ButtonVisual",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		BackgroundColor3 = Gui.tint("presetQuietPlusHover", Tokens.presets.quietPlusHover),
		ZIndex = 77,
	})
	Gui.corner(plusVisual, 4)
	local plusIcon = Icons.mount(plus, "Plus", Tokens.presets.quietPlus, 14)
	local editor = Gui.frame(
		body,
		{ Name = "PresetNameEditor", BackgroundTransparency = 1, Visible = false, ZIndex = 76 }
	)
	local editorMissing = Gui.frame(editor, {
		Name = "PresetPicture",
		Position = UDim2.fromOffset(0, 3),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = Gui.tint("presetMissingPicture", Tokens.presets.missingPicture),
		ZIndex = 76,
		Visible = false,
	})
	Gui.corner(editorMissing, 3)
	local editorPicture = Instance.new("ImageLabel")
	editorPicture.Name, editorPicture.BackgroundTransparency, editorPicture.ZIndex = "SnapshotPicture", 1, 76
	editorPicture.Size, editorPicture.Position, editorPicture.ScaleType =
		UDim2.fromOffset(16, 16), UDim2.fromOffset(1, 1), Enum.ScaleType.Fit
	editorPicture.Active, editorPicture.Selectable, editorPicture.Visible = false, false, false
	editorPicture.Parent = editorMissing
	local name = Gui.textbox(editor, {
		Name = "PresetName",
		Text = "",
		Font = Enum.Font.Gotham,
		TextSize = 11,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		RichText = false,
		ZIndex = 77,
	})
	corner(name, 4)
	Gui.stroke(name, Gui.tint("selStroke", Tokens.colors.selStroke, nil, true))
	local namePad = Instance.new("UIPadding")
	namePad.PaddingLeft, namePad.PaddingRight, namePad.Parent = UDim.new(0, 6), UDim.new(0, 6), name
	local editHint = Gui.label(editor, {
		Name = "PresetNameHint",
		Text = "",
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		RichText = false,
		ZIndex = 76,
	})
	local save = Gui.button(editor, "Save", {
		Name = "SavePresetName",
		TextSize = 10,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Tokens.colors.primaryText,
		ZIndex = 77,
	})
	local cancel = Gui.button(editor, "Cancel", {
		Name = "CancelPresetName",
		TextSize = 10,
		BackgroundColor3 = Gui.tint("segFill", Tokens.colors.segFill),
		TextColor3 = Tokens.colors.segText,
		ZIndex = 77,
	})
	corner(save, 4)
	corner(cancel, 4)
	save.BackgroundTransparency, cancel.BackgroundTransparency = 1, 1
	local saveVisual = Gui.frame(editor, {
		Name = "SaveVisual",
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		ZIndex = 76,
		Visible = false,
	})
	local cancelVisual = Gui.frame(editor, {
		Name = "CancelVisual",
		BackgroundColor3 = Gui.tint("segFill", Tokens.colors.segFill),
		ZIndex = 76,
		Visible = false,
	})
	Gui.corner(saveVisual, 4)
	Gui.corner(cancelVisual, 4)
	local list = Gui.scroller(body, {
		Name = "EffectPresetList",
		ZIndex = 76,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3,
		ClipsDescendants = true,
		Active = true,
	})
	local empty = Gui.label(list, {
		Name = "NoPresetsFound",
		Text = "",
		Font = Enum.Font.Gotham,
		TextSize = 10,
		RichText = false,
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 0, 24),
		ZIndex = 76,
		TextColor3 = Gui.colors.muted,
		Visible = false,
	})
	local firstHint = Gui.label(body, {
		Name = "FirstPresetHint",
		Text = "Press + to save the emitter you are editing.",
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		ZIndex = 76,
		Visible = false,
	})
	-- Public notice remains the same error surface used by toolbar creation.
	local notice = Gui.label(body, {
		Name = "CreationNotice",
		Text = "",
		TextSize = 10,
		TextColor3 = Tokens.colors.statusText,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		RichText = false,
		ZIndex = 76,
		Visible = false,
	})
	local divider = Gui.frame(body, {
		Name = "PresetStructureDivider",
		BackgroundColor3 = Gui.tint("menuDivider", Tokens.colors.menuDivider),
		ZIndex = 76,
	})
	local caption = Gui.label(body, {
		Name = "CreationStructureCaption",
		Text = "",
		Font = Enum.Font.Gotham,
		TextSize = 10,
		RichText = false,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		ZIndex = 76,
		TextColor3 = Gui.colors.text,
	})
	local captionPrefix = Gui.label(body, {
		Name = "CreationStructurePrefix",
		Text = "Creates:",
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		ZIndex = 76,
	})
	local submenu = Gui.scroller(overlay, {
		Name = "PresetActions",
		BackgroundTransparency = 0,
		BackgroundColor3 = Gui.tint("presetSubMenu", Tokens.presets.subMenuBg),
		ZIndex = 79,
		Visible = false,
		ClipsDescendants = true,
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	})
	Gui.corner(submenu, 6)
	local subStroke = Gui.stroke(submenu, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	local singleAction = false
	local applyHover: UIStroke? = nil
	scope:addCleanup(function()
		if applyHover and not applyHover.Parent then
			applyHover:Destroy()
		end
	end)
	local subButtons: { [string]: TextButton } = {}
	for i, action in { "Apply", "Rename", "Delete" } do
		local sub = Gui.button(submenu, action, {
			Name = action .. "Preset",
			Position = UDim2.fromOffset(5, 5 + (i - 1) * 24),
			Size = UDim2.new(1, -10, 0, 24),
			BackgroundTransparency = 1,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left,
			RichText = false,
			ZIndex = 80,
			AutoButtonColor = false,
		})
		corner(sub, 4)
		if action == "Delete" then
			sub.TextColor3 = Tokens.presets.dangerText
		end
		subButtons[action] = sub
	end
	SingleActionMenu.bind(submenu, subButtons.Apply, scope, function()
		return singleAction
	end)
	local rows: { [string]: TextButton } = {}
	local rowIcons: { [string]: Frame } = {}
	local modeDots: { [string]: Frame } = {}
	local dialog = Confirm.get(input)
	local presetRows: { [string]: Row } = {}
	local shown: { Item } = {}
	local opened, destroyed, epoch, generation = false, false, 0, 0
	local selectedId, subId, subWire, deleteId, deleteWire =
		"classic", nil :: string?, nil :: string?, nil :: string?, nil :: string?
	local query, message = "", ""
	local layout: Layout.Result? = nil
	local renderedDraft: Model.Draft? = nil
	local suppressText, suppressBlur, suspendBlur = false, false, false
	local busy, jobKind, queued = false, nil :: string?, nil :: Intent?
	local freeze, refreshPending = false, false
	local pressEnd: RBXScriptConnection? = nil
	local held: RBXScriptConnection? = nil
	-- N1: an RMB-drag menu opens at the cursor instead of above the button.
	local openPoint: Vector2? = nil
	local quickBusy = false
	local dismissal: RBXScriptConnection? = nil
	local jobs: { [thread]: boolean } = {}
	local picturePass = false
	local renamed: { id: string, before: string, after: string, epoch: number }? = nil
	local refresh: () -> ()
	local close: () -> ()
	local perform: (Intent) -> Model.Result
	local submit: (Intent) -> boolean
	local selectMode: (string) -> boolean
	local owner: any = { closed = false }
	local presentation, holdMode = "List", false
	local holdBinder: (() -> boolean)? = nil
	local ringScope: Scope.Scope? = nil
	local ring: any = nil
	local ringPage, ringHover, ringLocateCurrent = 1, 0, false
	local ringFit = 1
	local ringQuarter, ringInnerHover, ringFrame = 0, 0, 0
	local ringItems: { Item } = {}
	local ringBase: Intent? = nil
	local renderRing: () -> ()
	local ringPoint: (Vector2) -> boolean
	local releaseAt: (Vector2, boolean) -> boolean
	local wheel: (InputObject) -> boolean
	local refreshRingPictures: () -> ()
	local launcherKeyboard: ((InputObject) -> ())? = nil
	local classicWarmImage: ImageLabel? = nil
	local classicPreload: thread? = nil
	local function cancelClassicPreload()
		if classicPreload then
			pcall(task.cancel, classicPreload)
			classicPreload = nil
		end
	end
	local function mountClassicImage(): ImageLabel
		local image = Instance.new("ImageLabel")
		image.Name, image.Size, image.ZIndex = "ClassicWarmImage", UDim2.fromOffset(2, 2), -1
		image.BackgroundTransparency, image.BorderSizePixel, image.Interactable = 1, 0, false
		image:SetAttribute("PFXFixedPalette", true)
		image:SetAttribute("PFXUserColor", true)
		image:SetAttribute("PFXPressPassThrough", true)
		image:SetAttribute("PFXWheelPassThrough", true)
		-- All panel layouts cover the viewport origin with an opaque surface.
		image.Parent = host.Parent or host
		scope:own(image)
		return image
	end
	local function primeClassic()
		if anchor or config.picturePort or scope.destroyed or not widget.Enabled then
			return
		end
		local uri = model:picture("classic")
		local image = classicWarmImage or mountClassicImage()
		classicWarmImage = image
		local changed = image.Image ~= uri
		if changed then
			cancelClassicPreload()
			image.Image = uri
		end
		if uri ~= "" and (changed or not image.IsLoaded) and not classicPreload then
			classicPreload = task.defer(function()
				pcall(ContentProvider.PreloadAsync, ContentProvider, { image })
				if classicPreload == coroutine.running() then
					classicPreload = nil
				end
			end)
		end
	end
	if not anchor and not config.picturePort then
		scope:addCleanup(cancelClassicPreload)
		scope:track(widget:GetPropertyChangedSignal("Enabled"):Connect(function()
			if widget.Enabled then
				primeClassic()
			else
				cancelClassicPreload()
			end
		end))
	end
	local pictures = Pictures.new(scope, function(image, state)
		local parent = image.Parent
		if parent and parent:IsA("Frame") and parent.Name == "PresetPicture" then
			parent.BackgroundTransparency = if state == "Loaded" then 1 else 0
		end
	end, config.picturePort)
	local function current(intent: Intent): boolean
		return not destroyed
			and opened
			and widget.Enabled
			and epoch == intent.epoch
			and getMode() == intent.kind
			and model.ports.context() == intent.context
			and model.ports.target() == intent.target
			and sameSelection(intent.selection, model.ports.selection())
	end
	local function capture(action: string, id: string?, wire: string?): Intent
		local base = if action == "Create" and presentation == "Ring" then ringBase else nil
		return {
			action = action,
			id = id,
			wire = wire,
			kind = getMode() :: Creator.Kind,
			epoch = epoch,
			context = if base then base.context else model.ports.context(),
			target = if base then base.target else model.ports.target(),
			selection = table.clone(if base then base.selection else model.ports.selection()),
		}
	end
	local function itemFor(id: string): Item?
		if id == "classic" then
			return { id = id, name = "Classic", readonly = false } :: Item
		end
		local item = model.view and model.view.records[id]
		return if item
			then {
				id = item.id,
				name = item.name,
				wire = item.wire,
				readonly = item.readonly,
				problem = item.problem,
				group = if item.payload and item.payload.group then #item.payload.group.emitters else nil,
			}
			else nil
	end
	local function canCreate(item: Item?, kind: string): boolean
		return item ~= nil and not item.readonly and (item.group == nil or kind ~= "Emitter")
	end
	local function focusName()
		if opened and editor.Visible and not destroyed and not busy then
			name:CaptureFocus()
			name.SelectionStart, name.CursorPosition = 1, #name.Text + 1
		end
	end
	local function showId(id: string)
		for index, item in shown do
			if item.id == id then
				local y, height = (index - 1) * 24, PanelScale.logicalSize(list).Y
				local scroll = PanelScale.canvasPosition(list).Y
				PanelScale.setCanvasPosition(
					list,
					Vector2.new(
						0,
						if y < scroll
							then y
							else if y + 24 > scroll + height
								then math.max(0, y + 24 - height)
								else scroll
					)
				)
				return
			end
		end
	end
	local function updatePictures()
		picturePass = false
		if opened and presentation == "Ring" then
			refreshRingPictures()
			return
		end
		if not opened or not layout or layout.suspended or not widget.Enabled then
			pictures:clear()
			return
		end
		local low = math.max(PanelScale.logicalPosition(list, frame).Y - 24, 0)
		local high = math.min(
			PanelScale.logicalPosition(list, frame).Y + PanelScale.logicalSize(list).Y + 24,
			0 + PanelScale.logicalSize(frame).Y
		)
		for id, row in presetRows do
			if id == "classic" then
				continue
			end
			local y = PanelScale.logicalPosition(row.button, frame).Y
			if row.button.Visible and high > low and y + 24 > low and y < high then
				local uri, tint = model:picture(id)
				local ownEpoch, wire = epoch, row.item.wire
				pictures:set(row.picture, id, uri, tint, ownEpoch, function()
					return opened
						and not destroyed
						and widget.Enabled
						and epoch == ownEpoch
						and presetRows[id] == row
						and row.item.wire == wire
						and row.button.Visible
						and PanelScale.logicalPosition(row.button, frame).Y + 24 > math.max(
							PanelScale.logicalPosition(list, frame).Y - 24,
							0
						)
						and PanelScale.logicalPosition(row.button, frame).Y
							< math.min(
								PanelScale.logicalPosition(list, frame).Y
									+ PanelScale.logicalSize(list).Y
									+ 24,
								0 + PanelScale.logicalSize(frame).Y
							)
				end)
			else
				pictures:remove(row.picture)
			end
		end
		-- Snapshot name-row preview uses the captured native values, never a new target.
		local draft = model.draft
		if draft and draft.data and editorMissing.Visible then
			local Codec = require(script.Parent.Parent.studio.ValueCodec)
			local uri = Codec.decode(draft.data.properties.Texture)
			local color = Codec.decode(draft.data.properties.Color)
			local ownEpoch = epoch
			pictures:set(editorPicture, "draft", uri, color.Keypoints[1].Value, ownEpoch, function()
				return opened
					and not destroyed
					and model.draft == draft
					and epoch == ownEpoch
					and editorMissing.Visible
			end)
		else
			pictures:remove(editorPicture)
		end
	end
	local function requestPictures()
		if picturePass or destroyed or not opened then
			return
		end
		picturePass = true
		task.defer(function()
			if not destroyed then
				updatePictures()
			end
		end)
	end
	local function unfreeze()
		if pressEnd then
			pressEnd:Disconnect()
			pressEnd = nil
		end
		freeze = false
		if refreshPending and not destroyed then
			refreshPending = false
			refresh()
		end
	end
	local function hold(event: InputObject)
		unfreeze()
		freeze = true
		pressEnd = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
			if
				event.UserInputState == Enum.UserInputState.End
				or event.UserInputState == Enum.UserInputState.Cancel
			then
				task.defer(unfreeze)
			end
		end)
	end
	local function bindAction(
		control: TextButton,
		ownScope: Scope.Scope,
		action: string,
		id: (() -> (string?, string?))?,
		accept: (() -> boolean)?
	)
		local intent: Intent? = nil
		return Action.bind(
			control,
			ownScope,
			input,
			function()
				return { owner = owner, epoch = epoch, revision = 0, keyId = action }
			end,
			function()
				return if intent and current(intent) then generation else -1
			end,
			function()
				if (accept and not accept()) or not opened or (busy and jobKind ~= "Commit") then
					return false
				end
				local chosen: string? = nil
				local wire: string? = nil
				if id then
					chosen, wire = id()
				end
				intent = capture(action, chosen, wire)
				return true
			end,
			function()
				return if intent then submit(intent) else false
			end,
			nil,
			function(event)
				if event.UserInputType == Enum.UserInputType.Keyboard then
					return false -- Enter is routed once by key(), including focused native TextBoxes.
				end
				if not Input.isPress(event.UserInputType) or Input.isButton(event, "Middle") then
					return false
				end
				hold(event)
				return true
			end
		)
	end
	local function paintRow(row: Row)
		local focused = GuiService.SelectedObject
		local inRow = focused ~= nil and (focused == row.button or focused:IsDescendantOf(row.button))
		local selected = model.view and model.view.current == row.id
		local keyboardSelected = selectedId == row.id
		Gui.paint(
			row.button,
			"BackgroundColor3",
			if row.id == "classic" and selected
				then Gui.tint("accent", Gui.colors.accent, nil, true)
				else if selected or keyboardSelected
					then Gui.tint("selection", Tokens.colors.selFill, nil, true)
					else Gui.tint("presetRowHover", Tokens.presets.rowHover)
		)
		row.button.BackgroundTransparency = if selected or keyboardSelected or row.hover then 0 else 1
		row.stroke.Enabled = selected == true
		row.dot.Visible = selected == true
		row.more.Visible = row.hover or inRow or subId == row.id
		row.more.Active = not busy and not row.item.readonly
		row.name.TextColor3 = if row.id == "classic" and selected
			then Tokens.colors.primaryText
			else if row.item.readonly or (row.item.group ~= nil and getMode() == "Emitter")
				then Gui.colors.dim
				else Gui.colors.text
	end
	local function pointPreset(id: string): boolean
		if presentation == "Ring" then
			if not opened or destroyed or busy or model.draft then
				return false
			end
			local item = itemFor(id)
			local visible = false
			for _, shownItem in ringItems do
				if shownItem.id == id and item and shownItem.wire == item.wire then
					visible = true
					break
				end
			end
			if not visible or not item or not canCreate(item, getMode()) then
				return false
			end
			if not model:pointCurrent(id, item.wire) then
				return false
			end
			selectedId = id
			return true
		end
		local row = presetRows[id]
		if
			not opened
			or destroyed
			or busy
			or model.draft
			or not row
			or row.scope.destroyed
			or not row.button.Visible
		then
			return false
		end
		if not model:pointCurrent(id, row.item.wire) then
			return false
		end
		selectedId = id
		for _, other in presetRows do
			paintRow(other)
		end
		return true
	end
	local function canCreateAt(row: Row, point: Vector2): boolean
		if dialog.owns(frame) or not Pointer.contains(point, PanelScale.logicalSize(row.button)) then
			return false
		end
		return not row.more.Visible
			or not Pointer.contains(
				point - (PanelScale.logicalPosition(row.more, row.button)),
				PanelScale.logicalSize(row.more)
			)
	end
	local function removeRows()
		for id, row in presetRows do
			pictures:remove(row.picture)
			row.scope:destroy()
			presetRows[id] = nil
		end
	end
	local function makeRow(item: Item): Row
		local ownScope = Scope.new()
		local rowButton = Gui.button(list, "", {
			Name = "Preset_" .. item.id,
			Size = UDim2.new(1, 0, 0, 24),
			BackgroundTransparency = 1,
			ZIndex = 76,
			AutoButtonColor = false,
			Selectable = true,
		})
		ownScope:own(rowButton)
		Registry.tag(rowButton, QuickCodec.effectId(item.id))
		corner(rowButton, 4)
		local rowStroke = Gui.stroke(rowButton, Gui.tint("selStroke", Tokens.colors.selStroke, nil, true))
		rowStroke.Enabled = false
		local missing = Gui.frame(rowButton, {
			Name = "PresetPicture",
			Position = UDim2.fromOffset(6, 3),
			Size = UDim2.fromOffset(18, 18),
			BackgroundColor3 = Gui.tint("presetMissingPicture", Tokens.presets.missingPicture),
			ZIndex = 77,
			Active = false,
			Selectable = false,
		})
		Gui.corner(missing, 3)
		local picture = Instance.new("ImageLabel")
		picture.Name, picture.BackgroundTransparency, picture.ZIndex = "Texture", 1, 77
		picture.Position, picture.Size, picture.ScaleType =
			UDim2.fromOffset(1, 1), UDim2.fromOffset(16, 16), Enum.ScaleType.Fit
		picture.Active, picture.Selectable, picture.Visible, picture.Parent = false, false, false, missing
		local label = Gui.label(rowButton, {
			Name = "PresetTitle",
			Text = item.name,
			Position = UDim2.fromOffset(31, 0),
			Size = UDim2.new(1, -61, 1, 0),
			Font = Enum.Font.Gotham,
			TextSize = 11,
			RichText = false,
			ZIndex = 77,
		})
		local more = Gui.button(rowButton, "", {
			Name = "PresetMore",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(24, 24),
			BackgroundTransparency = 1,
			ZIndex = 78,
			Visible = false,
			AutoButtonColor = false,
		})
		local currentDot = Gui.frame(rowButton, {
			Name = "CurrentPreset",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -29, 0.5, 0),
			Size = UDim2.fromOffset(4, 4),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 77,
			Active = false,
		})
		Gui.corner(currentDot, 2)
		corner(more, 4)
		local moreVisual = Gui.frame(more, {
			Name = "ButtonVisual",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(20, 20),
			BackgroundTransparency = 1,
			BackgroundColor3 = Gui.tint("presetMorePressed", Tokens.presets.morePressed),
			ZIndex = 78,
		})
		Gui.corner(moreVisual, 4)
		Icons.mount(more, "More", Gui.colors.muted, 14)
		hint(more, "Preset actions")
		local row: Row = {
			id = item.id,
			item = item,
			scope = ownScope,
			button = rowButton,
			name = label,
			picture = picture,
			missing = missing,
			more = more,
			hover = false,
			stroke = rowStroke,
			dot = currentDot,
		}
		local function identity(): (string?, string?)
			return row.id, row.item.wire
		end
		bindAction(rowButton, ownScope, "Create", identity, function()
			return canCreateAt(row, input:position(rowButton))
		end)
		bindAction(more, ownScope, "More", identity)
		ownScope:track(rowButton.MouseEnter:Connect(function()
			row.hover = true
			pointPreset(row.id)
			paintRow(row)
		end))
		ownScope:track(rowButton.MouseLeave:Connect(function()
			row.hover = false
			paintRow(row)
		end))
		ownScope:track(more.MouseEnter:Connect(function()
			moreVisual.BackgroundTransparency = 0
		end))
		ownScope:track(more.MouseLeave:Connect(function()
			moreVisual.BackgroundTransparency = 1
		end))
		return row
	end
	local function placeSubmenu()
		local row = subId and presetRows[subId]
		if not row or not row.button.Visible or not opened then
			submenu.Visible = false
			return
		end
		local size = PanelScale.logicalSize(host)
		local position = PanelScale.logicalPosition(row.button, host)
		local bottom = position.Y + PanelScale.logicalSize(row.button).Y
		if
			bottom <= PanelScale.logicalPosition(list, host).Y
			or position.Y
				>= PanelScale.logicalPosition(list, host).Y + PanelScale.logicalSize(list, host).Y
		then
			submenu.Visible = false
			subId, subWire = nil, nil
			return
		end
		local item = row.item
		local target = model.ports.target()
		local canApply = target ~= nil and not item.readonly and not busy and item.group == nil
		local apply = subButtons.Apply
		apply.Text = if target then "Apply to " .. target.Name else "Apply to open emitter"
		apply.Active, apply.TextColor3 = canApply, if canApply then Gui.colors.text else Gui.colors.dim
		hint(
			apply,
			if canApply
				then "Apply this preset. Ctrl+Z to undo."
				elseif
					item.group
				then "Group presets create new effects; they cannot be applied to one emitter."
				else "Open an emitter in the editor first."
		)
		local count = if item.id == "classic" then 1 else 3
		singleAction = count == 1
		applyHover = applyHover or apply:FindFirstChild("HoverStroke") :: UIStroke?
		if applyHover then
			applyHover.Parent = if singleAction then nil else apply
		end
		apply.AutoButtonColor = not singleAction
		apply.Position = if singleAction then UDim2.fromOffset(0, 0) else UDim2.fromOffset(5, 5)
		apply.Size = if singleAction then UDim2.fromScale(1, 1) else UDim2.new(1, -10, 0, 24)
		Gui.paint(
			subStroke,
			"Color",
			if singleAction
				then Gui.tint("border", Gui.colors.border)
				else Gui.tint("chipStroke", Tokens.colors.chipStroke)
		)
		Gui.paint(
			submenu,
			"BackgroundColor3",
			if singleAction
				then Gui.tint("panel", Gui.colors.panel)
				else Gui.tint("presetSubMenu", Tokens.presets.subMenuBg)
		)
		local contentHeight = if singleAction then SingleActionMenu.height else count * 24 + 10
		subButtons.Rename.Visible, subButtons.Delete.Visible = count == 3, count == 3
		subButtons.Rename.Active, subButtons.Delete.Active =
			not busy and not item.readonly, not busy and not item.readonly
		local width, height =
			math.max(1, math.min(190, size.X - 8)), math.max(1, math.min(contentHeight, size.Y - 8))
		local x = position.X + PanelScale.logicalSize(row.button).X + 4
		if x + width + 4 > size.X then
			x = position.X - width - 4
		end
		submenu.Position = UDim2.fromOffset(
			math.clamp(x, 4, math.max(4, size.X - width - 4)),
			math.clamp(position.Y, 4, math.max(4, size.Y - height - 4))
		)
		submenu.Size, submenu.CanvasSize = UDim2.fromOffset(width, height), UDim2.fromOffset(0, contentHeight)
		submenu.Visible = true
	end
	local lastHelpPreset: string? = nil
	local lastHelpKind: string? = nil
	local lastHelpLeft: string? = nil
	local lastHelpRight: string? = nil
	local lastHelpMouse: any = nil
	refresh = function()
		if not destroyed then
			primeClassic()
		end
		if destroyed then
			return
		end
		for _, option in options do
			local enabled, reason = available(option.kind)
			local row = rows[option.kind]
			row.Active = enabled and not busy
			row:SetAttribute("Hint", if enabled then option.label else reason)
			Gui.paint(row, "BackgroundColor3", Gui.tint("canvas", Gui.colors.canvas))
			modeDots[option.kind].Visible = getMode() == option.kind
			Icons.color(rowIcons[option.kind], if enabled then Gui.colors.text else Gui.colors.dim)
			glyphs[option.kind].Visible = getMode() == option.kind
		end
		-- N2: the hint names what MMB will create.
		local view = model.view
		local record = if view and view.current ~= "classic" then view.records[view.current] else nil
		local left, right = "List", "Ring"
		if config.newMenus then
			left, right = config.newMenus()
		end
		local presetName = if record then record.name else "Classic"
		local currentKind = getMode()
		if
			lastHelpPreset ~= presetName
			or lastHelpKind ~= currentKind
			or lastHelpLeft ~= left
			or lastHelpRight ~= right
			or lastHelpMouse ~= input.mouseSettings
		then
			lastHelpPreset, lastHelpKind, lastHelpLeft, lastHelpRight, lastHelpMouse =
				presetName, currentKind, left, right, input.mouseSettings
			Help.apply(
				button,
				assert(Help.working("New", {
					mouse = input.mouseSettings,
					preset = presetName,
					kind = currentKind,
					left = left,
					right = right,
				}))
			)
		end
		if not opened then
			return
		end
		if freeze then
			refreshPending = true
			return
		end
		shown = {}
		local folded = if utf8.len(query) then Names.key(query) else ""
		local function append(item: Item, comparisonKey: string?)
			if query == "" or string.find(comparisonKey or Names.key(item.name), folded, 1, true) then
				table.insert(shown, item)
			end
		end
		append({ id = "classic", name = "Classic", readonly = false }, "classic")
		if model.view then
			for _, item in model.view.list do
				append({
					id = item.id,
					name = item.name,
					wire = item.wire,
					readonly = item.readonly,
					problem = item.problem,
					group = if item.payload and item.payload.group then #item.payload.group.emitters else nil,
				}, item.key)
			end
		end
		if presentation == "Ring" then
			renderRing()
			return
		end
		local active: { [string]: boolean } = {}
		for index, item in shown do
			active[item.id] = true
			local row = presetRows[item.id]
			if not row then
				row = makeRow(item)
				presetRows[item.id] = row
			end
			-- G2: group presets cannot be created as a bare emitter.
			local blocked = item.group ~= nil and getMode() == "Emitter"
			if item.id == "classic" then
				local uri, tint = model:picture(item.id)
				row.picture.Image, row.picture.ImageColor3, row.picture.Visible = uri, tint, uri ~= ""
			end
			row.item, row.button.Visible = item, true
			row.button.Active = not item.readonly and not busy and not blocked
			row.button.Position = UDim2.fromOffset(0, (index - 1) * 24)
			row.name.Text = item.name
				.. (if item.readonly then " - newer version" else "")
				.. (if item.group then string.format(" · group · %d emitters", item.group) else "")
			hint(
				row.button,
				if item.readonly
					then item.problem or "Update the plugin to use this preset."
					elseif blocked then "Group presets create a Part or an Attachment. Choose another type."
					else item.name .. " - Create effect"
			)
			paintRow(row)
		end
		for id, row in presetRows do
			if not active[id] then
				-- Retain the same GUI owner for filtering and focus changes; images are released.
				row.button.Visible = false
				pictures:remove(row.picture)
			end
			if id ~= "classic" and (not model.view or not model.view.records[id]) then
				pictures:remove(row.picture)
				row.scope:destroy()
				presetRows[id] = nil
			end
		end
		empty.Visible, empty.Text = #shown == 0, 'No presets match "' .. query .. '".'
		list.CanvasSize = UDim2.fromOffset(0, math.max(24, #shown * 24))
		local total = 1 + (if model.view then model.view.count else 0)
		search.Visible, title.Visible = total >= 9, total < 9
		search.PlaceholderText = "Search " .. total .. " presets"
		local saveEnabled, reason = model:canSave()
		plus.Active = saveEnabled and not busy
		hint(plus, reason)
		Icons.color(
			plusIcon,
			if saveEnabled and not busy then Tokens.presets.quietPlus else Tokens.presets.quietPlusDisabled
		)
		local draft = model.draft
		editor.Visible = draft ~= nil
		if draft ~= renderedDraft then
			renderedDraft = draft
			if draft then
				suppressText = true
				name.Text = draft.name
				suppressText = false
			end
		end
		local isSave = draft ~= nil and draft.kind == "Save"
		save.Visible, cancel.Visible = isSave, isSave
		saveVisual.Visible, cancelVisual.Visible = isSave, isSave
		save.Active, cancel.Active, name.TextEditable = not busy, not busy, not busy
		local replace = draft ~= nil and draft.conflictId ~= nil
		save.Text = if replace then "Replace" else "Save"
		Gui.paint(
			saveVisual,
			"BackgroundColor3",
			if replace then Tokens.presets.replaceFill else Gui.tint("accent", Gui.colors.accent, nil, true)
		)
		save.TextColor3 = if replace then Gui.colors.white else Tokens.colors.primaryText
		editHint.Text = if isSave
				and draft
				and draft.group
			then string.format("Group · %d emitters. Enter to save, Esc to cancel.", #draft.group.emitters)
			elseif isSave and draft and draft.target then "From "
				.. draft.target.Name
				.. ". Enter to save, Esc to cancel."
			else "Enter to rename, Esc to cancel."
		local text = if busy
			then (if model.message ~= "" then model.message else "Saving")
			else if model.message ~= "" then model.message else message
		notice.Text, notice.Visible = text, text ~= ""
		local width = math.max(1, math.min(230, PanelScale.logicalSize(host).X - 18))
		local textHeight = if text == ""
			then 0
			else math.min(
				96,
				TextService:GetTextSize(text, 10, Enum.Font.Gotham, Vector2.new(width, 1000)).Y + 6
			)
		caption.Text = (phrases :: any)[getMode()]
		local captionStacked = width < 90
		local captionHeight = TextService:GetTextSize(
			caption.Text,
			10,
			Enum.Font.Gotham,
			Vector2.new(math.max(1, width - (if captionStacked then 0 else 42)), 1000)
		).Y + (if captionStacked then 14 else 0)
		local result = Layout.calculate(
			PanelScale.logicalSize(host),
			openPoint or (PanelScale.logicalPosition(button, host)),
			#shown,
			if draft then draft.kind else nil,
			total == 1 and not draft,
			textHeight,
			captionHeight
		)
		layout = result
		suspendBlur = result.suspended
		frame.Visible = not result.suspended
		frame.Position, frame.Size =
			UDim2.fromOffset(result.position.X, result.position.Y),
			UDim2.fromOffset(result.size.X, result.size.Y)
		body.CanvasSize, body.Visible = UDim2.fromOffset(0, result.contentHeight), not result.suspended
		local inner = result.innerWidth
		header.Position, header.Size = UDim2.fromOffset(5, result.headerY), UDim2.fromOffset(inner, 24)
		search.Size = UDim2.fromOffset(math.max(1, inner - 28), 24)
		editor.Position, editor.Size =
			UDim2.fromOffset(5, result.editorY), UDim2.fromOffset(inner, result.editorHeight)
		editorMissing.Visible = isSave and inner >= 86
		local inset = if editorMissing.Visible then 25 else 0
		name.Position, name.Size =
			UDim2.fromOffset(inset, 0), UDim2.fromOffset(math.max(1, inner - inset), 24)
		editHint.Position, editHint.Size = UDim2.fromOffset(0, 25), UDim2.fromOffset(inner, 14)
		local actionWidth = math.min(54, math.max(24, (inner - 4) / 2))
		save.Position, save.Size = UDim2.fromOffset(0, 40), UDim2.fromOffset(actionWidth, 24)
		cancel.Position, cancel.Size =
			UDim2.fromOffset(if inner >= 52 then actionWidth + 4 else 0, if inner >= 52 then 40 else 66),
			UDim2.fromOffset(actionWidth, 24)
		saveVisual.Position, saveVisual.Size = UDim2.fromOffset(0, 41), UDim2.fromOffset(actionWidth, 22)
		cancelVisual.Position, cancelVisual.Size =
			UDim2.fromOffset(if inner >= 52 then actionWidth + 4 else 0, if inner >= 52 then 41 else 67),
			UDim2.fromOffset(actionWidth, 22)
		list.Position, list.Size =
			UDim2.fromOffset(5, result.listY), UDim2.fromOffset(inner, result.listHeight)
		firstHint.Visible = result.hintHeight > 0
		firstHint.Position, firstHint.Size =
			UDim2.fromOffset(5, result.hintY), UDim2.fromOffset(inner, result.hintHeight)
		notice.Position, notice.Size =
			UDim2.fromOffset(5, result.messageY), UDim2.fromOffset(inner, result.messageHeight)
		divider.Position, divider.Size = UDim2.fromOffset(5, result.dividerY), UDim2.fromOffset(inner, 1)
		local modeWidth = (inner - (result.modeColumns - 1) * 3) / result.modeColumns
		for index, option in options do
			local col, line = (index - 1) % result.modeColumns, math.floor((index - 1) / result.modeColumns)
			rows[option.kind].Position =
				UDim2.fromOffset(5 + col * (modeWidth + 3), result.modesY + line * 29)
			rows[option.kind].Size = UDim2.fromOffset(math.max(1, modeWidth), 26)
			local dotInset = math.clamp(modeWidth - 23, 0, 4)
			modeDots[option.kind].Position = UDim2.new(1, -dotInset, 0, 4)
			rowIcons[option.kind].Position =
				UDim2.fromOffset(math.min(modeWidth / 2, modeWidth - dotInset - 15), 13)
		end
		captionPrefix.Position, captionPrefix.Size =
			UDim2.fromOffset(5, result.captionY), UDim2.fromOffset(math.min(42, inner), 14)
		caption.Position, caption.Size =
			UDim2.fromOffset(
				5 + (if captionStacked then 0 else 42),
				result.captionY + (if captionStacked then 14 else 0)
			),
			UDim2.fromOffset(
				math.max(1, inner - (if captionStacked then 0 else 42)),
				result.captionHeight - (if captionStacked then 14 else 0)
			)
		placeSubmenu()
		if result.suspended then
			pictures:clear()
		else
			requestPictures()
		end
	end
	close = function()
		dialog.dismiss(frame)
		if held then
			held:Disconnect()
			held = nil
		end
		if dismissal then
			dismissal:Disconnect()
			dismissal = nil
		end
		epoch += 1
		generation += 1
		local wasOpen = opened
		opened, freeze, refreshPending, queued = false, false, false, nil
		if ringScope then
			ringScope:destroy()
			ringScope = nil
		end
		ring, ringBase, ringItems, ringHover = nil, nil, {}, 0
		holdBinder = nil
		ringQuarter, ringInnerHover = 0, 0
		openPoint = nil
		if pressEnd then
			pressEnd:Disconnect()
			pressEnd = nil
		end
		suppressBlur = true
		if name:IsFocused() then
			name:ReleaseFocus(false)
		end
		if search:IsFocused() then
			search:ReleaseFocus(false)
		end
		suppressBlur = false
		frame.Visible, shield.Visible, overlay.Visible, submenu.Visible = false, false, false, false
		subId, subWire, deleteId, deleteWire = nil, nil, nil, nil
		pictures:clear()
		removeRows()
		renderedDraft, layout, message, renamed = nil, nil, "", nil
		if wasOpen then
			model:dismiss()
		end
		-- A blur-save may finish before the outside press is released. Its
		-- existing InputAdapter fence survives popup teardown until native End.
		if not input.blockedButton then
			input:clearFence()
		end
	end
	local function open(
		errorMessage: string?,
		at: Vector2?,
		variant: string?,
		holding: boolean?,
		bindHold: (() -> boolean)?
	)
		if destroyed or scope.destroyed or busy then
			return
		end
		local left = "List"
		if config.newMenus then
			left = config.newMenus()
		end
		local chosen = variant or left
		local extent = PanelScale.logicalSize(host)
		if chosen == "Ring" and math.min(extent.X, extent.Y) < 252 * 0.6 then
			chosen = "List"
		end
		if chosen == "Off" then
			return
		end
		if opened then
			close()
		end
		beforeOpen()
		presentation, holdMode = if chosen == "Ring" then "Ring" else "List", holding == true
		holdBinder = bindHold
		openPoint = at
		epoch += 1
		generation += 1
		query, message, selectedId = "", errorMessage or "", "classic"
		suppressText = true
		search.Text = ""
		suppressText = false
		body.CanvasPosition, list.CanvasPosition = Vector2.zero, Vector2.zero
		opened = true
		if bindHold and not bindHold() then
			close()
			return
		end
		body.Visible = presentation == "List"
		frame.BackgroundTransparency, frameStroke.Enabled =
			if presentation == "Ring" then 1 else 0, presentation == "List"
		ringPage, ringHover, ringLocateCurrent = 1, 0, true
		ringQuarter, ringInnerHover = 0, 0
		ringBase = if presentation == "Ring" then capture("Create") else nil
		-- Assemble the Classic row with its source before exposing the List menu.
		if presentation == "List" then
			refresh()
		end
		shield.Visible, overlay.Visible = true, true
		local ownEpoch = epoch
		model:open()
		if not opened or ownEpoch ~= epoch or destroyed then
			return
		end
		selectedId = if model.view then model.view.current else "classic"
		ringLocateCurrent = true
		if errorMessage then
			model.message = errorMessage
		end
		refresh()
		showId(selectedId)
	end
	local function commitName(replace: boolean?): Model.Result
		local draft = model.draft
		if draft and renderedDraft == draft then
			-- Read the actual TextBox before an action, including Deferred signals.
			model:setName(name.Text)
		end
		local result = model:commit(replace)
		if result.ok and draft and draft.kind == "Rename" and draft.id and draft.wire and result.wire then
			renamed = { id = draft.id, before = draft.wire, after = result.wire, epoch = epoch }
		end
		return result
	end
	local function ownRevision(intent: Intent)
		local confirmed = renamed
		if
			confirmed
			and confirmed.epoch == intent.epoch
			and confirmed.id == intent.id
			and confirmed.before == intent.wire
		then
			intent.wire = confirmed.after
		end
	end
	perform = function(intent: Intent): Model.Result
		if not current(intent) then
			return { ok = false, message = "Preset action context changed. Try again." }
		end
		if intent.action == "Commit" then
			return commitName(false)
		elseif intent.action == "Save" then
			return commitName(model.draft ~= nil and model.draft.conflictId ~= nil)
		elseif intent.action == "Cancel" then
			model:cancel()
			return { ok = true }
		end
		if model.draft and intent.action ~= "Plus" and not commitName().ok then
			return { ok = false, message = model.message }
		end
		ownRevision(intent)
		if not current(intent) then
			return { ok = false, message = "Preset action context changed while saving its name." }
		end
		if intent.action == "Create" then
			if not canCreate(itemFor(intent.id or selectedId), intent.kind) then
				return { ok = false, message = "Select an available preset for this structure." }
			end
			return config.create(intent.kind, intent.id or selectedId, intent.wire)
		elseif intent.action == "Apply" and intent.id then
			return config.apply(intent.id, intent.wire)
		elseif intent.action == "Plus" then
			return { ok = model:beginSave(), message = model.message }
		elseif intent.action == "Rename" and intent.id then
			local item = itemFor(intent.id)
			if not item or item.wire ~= intent.wire then
				return { ok = false, message = "Preset changed. Reopen its actions." }
			end
			return { ok = model:beginRename(intent.id), message = model.message }
		elseif intent.action == "More" and intent.id then
			subId, subWire = if subId == intent.id then nil else intent.id, intent.wire
			deleteId, deleteWire = nil, nil
			return { ok = true }
		elseif intent.action == "ConfirmDelete" and intent.id then
			local item = itemFor(intent.id)
			if not item or item.wire ~= intent.wire then
				return { ok = false, message = "Preset changed. Reopen its actions." }
			end
			local deletion = table.clone(intent)
			deletion.action = "Delete"
			local shownDialog = dialog.show(
				frame,
				"Delete this preset?",
				'Remove "' .. item.name .. '" from your saved effects.',
				"Delete preset",
				function(accepted)
					if not accepted then
						deleteId, deleteWire = nil, nil
						return true
					end
					return submit(deletion)
				end,
				subButtons.Delete
			)
			if shownDialog then
				deleteId, deleteWire, subId, subWire = intent.id, intent.wire, nil, nil
			end
			return { ok = shownDialog }
		elseif intent.action == "CancelDelete" then
			dialog.dismiss(frame)
			deleteId, deleteWire = nil, nil
			return { ok = true }
		elseif intent.action == "Delete" and intent.id and intent.wire then
			if deleteId ~= intent.id or deleteWire ~= intent.wire then
				return { ok = false, message = "Reopen the delete confirmation." }
			end
			local result = model:delete(intent.id, intent.wire)
			dialog.dismiss(frame)
			if result.ok then
				deleteId, deleteWire = nil, nil
			end
			return result
		elseif intent.action == "Close" then
			close()
			return { ok = true }
		end
		return { ok = false, message = "Preset action is unavailable." }
	end
	submit = function(intent: Intent): boolean
		if not current(intent) then
			return false
		end
		if busy then
			-- One following semantic action may wait for the native blur save.
			if jobKind == "Commit" and not queued and intent.action ~= "Commit" then
				queued = intent
				return true
			end
			return false
		end
		busy, jobKind = true, intent.action
		refresh()
		local worker: thread
		worker = coroutine.create(function()
			local ok, result = pcall(perform, intent)
			local outcome: Model.Result = if ok
				then result
				else {
					ok = false,
					message = "Could not complete preset action: " .. ErrorText.clean(result),
				}
			jobs[coroutine.running()] = nil
			busy, jobKind = false, nil
			local following = queued
			queued = nil
			if not destroyed and opened and epoch == intent.epoch then
				message = outcome.message or ""
				if outcome.ok and (intent.action == "Save" or intent.action == "Commit") and outcome.id then
					selectedId = outcome.id
					query, suppressText = "", true
					search.Text = ""
					suppressText = false
				end
				if outcome.ok and intent.action == "Create" then
					close()
				else
					if intent.action == "Rename" or intent.action == "Apply" then
						subId, subWire = nil, nil
					end
					refresh()
					if outcome.id then
						showId(outcome.id)
					end
					if outcome.ok and (intent.action == "Plus" or intent.action == "Rename") then
						focusName()
					end
				end
				if following and outcome.ok and current(following) then
					submit(following)
				end
			end
		end)
		jobs[worker] = true
		task.spawn(worker)
		return true
	end
	for _, option in options do
		local control =
			Gui.button(body, "", { Name = "Create" .. option.kind, ZIndex = 76, AutoButtonColor = false })
		corner(control, 4)
		rows[option.kind] = control
		rowIcons[option.kind] = Icons.mount(control, "Create" .. option.kind, Gui.colors.text, 16)
		local dot = Gui.frame(control, {
			Name = "SelectedStructure",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(6, 6),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			Interactable = false,
			ZIndex = 78,
		})
		Gui.corner(dot, 3)
		modeDots[option.kind] = dot
		hint(control, option.label)
		-- N1: while RMB is held from New, hovering a type switches it.
		scope:track(control.MouseEnter:Connect(function()
			if held and opened then
				selectMode(option.kind)
			end
		end))
		local lease = Action.bind(control, scope, input, function()
			return { owner = owner, epoch = epoch, revision = 0 }
		end, function()
			return generation
		end, function()
			return opened and not busy
		end, function()
			if not available(option.kind) then
				return false
			end
			setMode(option.kind)
			refresh()
			return true
		end)
		-- Native callbacks and tests use the same ActionLease; no synthetic input is generated.
		control:SetAttribute("Action", "Choose structure")
		if not lease then
			error("Creation structure action was not bound")
		end
	end
	bindAction(plus, scope, "Plus")
	bindAction(save, scope, "Save")
	bindAction(cancel, scope, "Cancel")
	for _, action in { "Apply", "Rename", "Delete" } do
		bindAction(
			subButtons[action],
			scope,
			if action == "Delete" then "ConfirmDelete" else action,
			function()
				return subId, subWire
			end
		)
	end
	selectMode = function(kind: string): boolean
		if not rows[kind] or not available(kind) or busy then
			return false
		end
		setMode(kind)
		generation += 1
		refresh()
		return true
	end
	local function atPoint(point: Vector2): string?
		if not frame.Visible then
			return nil
		end
		for kind, row in rows do
			local offset = point - (PanelScale.logicalPosition(row, host))
			if
				offset.X >= 0
				and offset.Y >= 0
				and offset.X <= PanelScale.logicalSize(row).X
				and offset.Y <= PanelScale.logicalSize(row).Y
			then
				return kind
			end
		end
		return nil
	end
	local function presetAt(point: Vector2): Row?
		if not frame.Visible then
			return nil
		end
		local top = PanelScale.logicalPosition(list, host)
		if not Pointer.contains(point - top, PanelScale.logicalSize(list)) then
			return nil
		end
		for _, row in presetRows do
			local offset = point - (PanelScale.logicalPosition(row.button, host))
			if row.button.Visible and row.button.Active and canCreateAt(row, offset) then
				return row
			end
		end
		return nil
	end
	local function ringAt(point: Vector2): (string?, number?)
		if not opened or not ring or not frame.Visible then
			return nil, nil
		end
		local count = if ringQuarter > 0 and available(options[ringQuarter].kind) then #ringItems else 0
		return RingView.hit(
			(point - PanelScale.logicalPosition(ring.root, host)) / ringFit,
			ringQuarter,
			count
		)
	end
	ringPoint = function(point: Vector2): boolean
		if not opened or not ring or busy or presentation ~= "Ring" then
			return false
		end
		local family, index = ringAt(point)
		local hover = if family == "Outer" and index and ringItems[index] then index else 0
		local innerHover = if family == "Inner" and index then index else 0
		local changed = hover ~= ringHover or innerHover ~= ringInnerHover
		ringHover = hover
		ringInnerHover = innerHover
		local accepted = false
		if family == "Inner" and index then
			changed = changed or ringQuarter ~= index
			ringQuarter = index
			local kind = options[index].kind
			accepted = available(kind)
			if accepted and getMode() ~= kind then
				selectMode(kind)
				changed = true
			end
		elseif hover > 0 then
			local item = ringItems[hover]
			local old = model.view and model.view.current
			accepted = pointPreset(item.id)
			changed = changed or (model.view ~= nil and model.view.current ~= old)
		end
		if changed then
			generation += 1
			renderRing()
		end
		return accepted
	end
	refreshRingPictures = function()
		if not opened or presentation ~= "Ring" or not ring or not widget.Enabled then
			return
		end
		local ownRing, ownEpoch, ownPage = ring, epoch, ringPage
		for index, slot in ownRing.slots do
			local item = ringItems[index]
			if item and item.id == "classic" then
				pictures:remove(slot.picture)
				local uri, tint = model:picture("classic")
				slot.picture:SetAttribute("PFXUserColor", true)
				if slot.picture.Image ~= uri then
					slot.picture.Image = uri
				end
				slot.picture.ImageColor3, slot.picture.Visible = tint, uri ~= ""
			elseif item then
				if pictures:state(slot.picture) == "Off" then
					slot.picture.Image, slot.picture.Visible = "", false
				end
				local uri, tint = model:picture(item.id)
				pictures:set(slot.picture, item.id, uri, tint, ownEpoch, function()
					local currentItem = itemFor(item.id)
					return opened
						and not destroyed
						and widget.Enabled
						and epoch == ownEpoch
						and ring == ownRing
						and ringPage == ownPage
						and ringItems[index] == item
						and currentItem ~= nil
						and currentItem.wire == item.wire
						and ringBase ~= nil
						and ringBase.context == model.ports.context()
						and ringBase.target == model.ports.target()
						and sameSelection(ringBase.selection, model.ports.selection())
				end)
			else
				pictures:remove(slot.picture)
				slot.picture.Image, slot.picture.Visible = "", false
			end
		end
	end
	local wheelSeen: { [InputObject]: { frame: number, position: Vector3 } } = setmetatable(
		{},
		{ __mode = "k" }
	) :: any
	wheel = function(event: InputObject): boolean
		if not opened or presentation ~= "Ring" or event.UserInputType ~= Enum.UserInputType.MouseWheel then
			return false
		end
		if holdMode and not held then
			return false
		end
		local previous = wheelSeen[event]
		if previous and previous.frame == ringFrame and previous.position == event.Position then
			return true
		end
		wheelSeen[event] = { frame = ringFrame, position = event.Position }
		local pages = math.max(1, math.ceil(#shown / 8))
		local nextPage = math.clamp(ringPage - math.sign(Input.wheelDelta(event)), 1, pages)
		if nextPage ~= ringPage and not busy then
			ringPage, ringHover = nextPage, 0
			generation += 1
			refresh()
			ringPoint(input:position(host))
		end
		return true
	end
	renderRing = function()
		if not ring then
			local ownScope = Scope.new()
			ringScope = ownScope
			local ok, view =
				pcall(RingView.new, frame, ownScope, config.appearance or Preferences.load(nil, 0.01))
			if not ok then
				ownScope:destroy()
				ringScope = nil
				presentation = "List"
				holdMode = false
				refresh()
				return
			end
			ring = view
			local ownRing, ownEpoch = ring, epoch
			local intent: Intent? = nil
			local pressedFamily: string?, pressedIndex: number?
			ownRing.lease = Action.bind(
				ownRing.canvas,
				ownScope,
				input,
				function()
					return { owner = owner, epoch = epoch, revision = 0, keyId = "RingCreate" }
				end,
				function()
					return if intent and current(intent) then generation else -1
				end,
				function(isRight)
					if isRight or holdMode or busy or not opened or ring ~= ownRing then
						return false
					end
					local point = input:position(host)
					local family, index = ringAt(point)
					if family == "Center" or family == nil then
						close()
						return false
					end
					if not ringPoint(point) then
						return false
					end
					local item = itemFor(if model.view then model.view.current else "classic")
					if not item or not canCreate(item, getMode()) then
						return false
					end
					local selected = capture("Create", item.id, item.wire)
					intent = selected
					pressedFamily, pressedIndex = family, index
					return current(selected)
				end,
				function()
					return intent ~= nil and submit(intent)
				end,
				nil,
				function(event)
					return Input.isButton(event, "Left")
				end,
				nil,
				function()
					if not opened or ring ~= ownRing then
						return false
					end
					local family, index = ringAt(input:position(host))
					if family == "Center" or family == nil then
						close()
						return false
					end
					return intent ~= nil
						and family == pressedFamily
						and index == pressedIndex
						and available(intent.kind)
				end
			)
			local ringSurfaces: { Instance } = { ownRing.root }
			for _, descendant in ownRing.root:GetDescendants() do
				if descendant:IsA("GuiObject") and descendant.Interactable then
					table.insert(ringSurfaces, descendant)
				end
			end
			for _, surface in ringSurfaces do
				if surface:IsA("GuiObject") then
					ownScope:track(surface.InputChanged:Connect(function(event)
						if not ownScope.destroyed and epoch == ownEpoch and ring == ownRing then
							wheel(event)
						end
					end))
					if anchor then
						ownScope:track(surface.InputBegan:Connect(function(event)
							if launcherKeyboard and not ownScope.destroyed then
								launcherKeyboard(event)
							end
						end))
					end
				end
			end
			local previous: Vector2? = nil
			local previousPosition: Vector2? = nil
			ownScope:track(game:GetService("RunService").Heartbeat:Connect(function()
				ringFrame += 1
				if ownScope.destroyed or not opened or epoch ~= ownEpoch or ring ~= ownRing then
					return
				end
				local point, position = input:position(host), PanelScale.logicalPosition(frame, host)
				if point ~= previous or position ~= previousPosition then
					previous, previousPosition = point, position
					ringPoint(point)
				end
			end))
		end
		if ringLocateCurrent then
			for index, item in shown do
				if model.view and item.id == model.view.current then
					ringPage = math.floor((index - 1) / 8) + 1
					break
				end
			end
			ringLocateCurrent = false
		end
		local pages = math.max(1, math.ceil(#shown / 8))
		ringPage = math.clamp(ringPage, 1, pages)
		ringItems = {}
		for index = (ringPage - 1) * 8 + 1, math.min(ringPage * 8, #shown) do
			table.insert(ringItems, shown[index])
		end
		if not ringItems[ringHover] then
			ringHover = 0
		end
		local availability = {}
		for index, option in options do
			availability[index] = available(option.kind)
		end
		local pointed = ringItems[ringHover] or itemFor(if model.view then model.view.current else "classic")
		local disabled = ringQuarter > 0 and not availability[ringQuarter]
		local structure = options[if ringQuarter > 0 then ringQuarter else 1].label
		local ringCaption = if disabled
			then "Select a Part or Attachment first"
			elseif
				pointed
				and pointed.group
				and getMode() == "Emitter"
			then "Select a structure with a Part or Attachment for a Group preset"
			else structure .. " · " .. (if pointed then pointed.name else "Classic")
		local height = ring.paint({
			quarter = ringQuarter,
			inner = ringInnerHover,
			outer = ringHover,
			items = ringItems,
			page = ringPage,
			pages = pages,
			caption = if message ~= "" then message else ringCaption,
			available = availability,
			current = if model.view then model.view.current else "classic",
		})
		local size = PanelScale.logicalSize(host)
		ringFit = math.min(1, size.X / 252, size.Y / 252)
		if ringFit < 0.6 then
			open(nil, openPoint, "List", holdMode, holdBinder)
			return
		end
		-- Reserve the live caption and, when present, the page dots below the fan.
		ringFit = math.min(ringFit, size.Y / height)
		if ringFit < 0.6 then
			open(nil, openPoint, "List", holdMode, holdBinder)
			return
		end
		ring.scale.Scale = ringFit
		local anchorPoint = openPoint
			or (PanelScale.logicalPosition(button, host) + PanelScale.logicalSize(button) / 2)
		local w, h = 244 * ringFit, height * ringFit
		local padX, padY = math.min(4, (size.X - w) / 2), math.min(4, (size.Y - h) / 2)
		frame.Size = UDim2.fromOffset(w, h)
		frame.Position = UDim2.fromOffset(
			math.clamp(anchorPoint.X - 122 * ringFit, padX, math.max(padX, size.X - w - padX)),
			math.clamp(anchorPoint.Y - 122 * ringFit, padY, math.max(padY, size.Y - h - padY))
		)
		frame.Visible, ring.root.Visible, ring.canvas.Active = true, true, not busy and not holdMode
		refreshRingPictures()
	end
	-- Releasing over a type creates the highlighted preset with that structure;
	-- Release outside cancels creation while retaining the pointed preset.
	releaseAt = function(point: Vector2, cancelled: boolean): boolean
		if not opened or destroyed or busy then
			return false
		end
		if cancelled then
			close()
			return false
		end
		if presentation == "Ring" then
			local family = ringAt(point)
			if (family ~= "Inner" and family ~= "Outer") or not ringPoint(point) then
				close()
				return false
			end
			local item = itemFor(if model.view then model.view.current else "classic")
			return item ~= nil
				and canCreate(item, getMode())
				and submit(capture("Create", item.id, item.wire))
		end
		local kind = atPoint(point)
		if kind then
			if not selectMode(kind) then
				return false
			end
			local id = if model.view then model.view.current else "classic"
			local item = itemFor(id)
			return item ~= nil
				and canCreate(item, getMode())
				and submit(capture("Create", item.id, item.wire))
		end
		local row = presetAt(point)
		if row then
			return submit(capture("Create", row.id, row.item.wire))
		end
		close()
		return false
	end
	-- N2: MMB creates the current type with the current preset, no menu.
	local function createLast(): boolean
		-- One MMB creation at a time: a fast double click must not race a second
		-- creation into the "operation already active" error menu.
		if destroyed or busy or opened or quickBusy then
			return false
		end
		local enabled, reason = available(getMode())
		if not enabled then
			open(reason)
			return false
		end
		local kind: Creator.Kind = getMode() :: any
		local currentId = if model.view then model.view.current else "classic"
		local record = if model.view then model.view.records[currentId] else nil
		local wire = if record then record.wire else nil
		quickBusy = true
		local worker = coroutine.create(function()
			pcall(config.create, kind, currentId, wire)
			quickBusy = false
			jobs[coroutine.running()] = nil
		end)
		jobs[worker] = true
		task.spawn(worker)
		return true
	end
	local spendLeftClick = false
	local newLease = Action.bind(button, scope, input, function()
		return { owner = owner, epoch = epoch, revision = 0 }
	end, function()
		return generation
	end, function()
		return not busy
	end, function()
		-- Physical Left presses are handled on InputBegan (hold-drag-release or click-stay-open).
		if spendLeftClick then
			spendLeftClick = false
			return true
		end
		if opened then
			close()
		else
			open()
		end
		return true
	end, function()
		-- RMB opens on press for the hold-and-release gesture.
		return true
	end, function(event)
		return not input:matches("repeatNew", event, nil, button)
	end)
	local function press(event: InputObject, anchorPoint: Vector2?)
		if input:matches("repeatNew", event, nil, button) then
			if not input:isBlocked(event, button) then
				createLast()
			end
			return
		end
		-- Both List and Ring support hold-drag-release on whichever button opens them;
		-- a stationary click on List keeps it open, while a stationary click on Ring cancels.
		local leftMode, right = "List", "Ring"
		if config.newMenus then
			leftMode, right = config.newMenus()
		end
		local isLeft = Input.isButton(event, "Left")
		if
			not (isLeft or Input.isButton(event, "Right"))
			or input:isBlocked(event, button)
			or event.UserInputState == Enum.UserInputState.End
			or event.UserInputState == Enum.UserInputState.Cancel
		then
			return
		end
		local mode = if isLeft then leftMode else right
		if mode == "Off" then
			return
		end
		if isLeft then
			spendLeftClick = true
		end
		if opened then
			close()
			return
		end
		local start = input:position(host)
		local targetAnchor = if mode == "Ring" then (anchorPoint or start) else anchorPoint
		open(nil, targetAnchor, mode, true, function()
			if
				event.UserInputState == Enum.UserInputState.End
				or event.UserInputState == Enum.UserInputState.Cancel
			then
				return false
			end
			local hasSignal, changedSignal = pcall(function()
				return (event :: any):GetPropertyChangedSignal("UserInputState")
			end)
			if not hasSignal or not changedSignal then
				if mode == "List" then
					holdMode = false
					return true
				end
				return false
			end
			local ownEpoch = epoch
			local ownConnection: RBXScriptConnection? = nil
			ownConnection = changedSignal:Connect(function()
				if not opened or ownEpoch ~= epoch or held ~= ownConnection then
					return
				end
				local cancelled = event.UserInputState == Enum.UserInputState.Cancel
				if cancelled or event.UserInputState == Enum.UserInputState.End then
					if ownConnection then
						ownConnection:Disconnect()
					end
					held = nil
					local point = input:position(host)
					local stationary = (point - start).Magnitude < 4
					if presentation == "List" and not cancelled and stationary then
						holdMode = false
						holdBinder = nil
						refresh()
						return
					end
					releaseAt(point, cancelled or (presentation == "Ring" and stationary))
				end
			end)
			held = ownConnection
			return true
		end)
	end
	scope:track(button.InputBegan:Connect(press))
	-- The MMB hint names the current preset and live button bindings; refresh on hover.
	scope:track(button.MouseEnter:Connect(function()
		if not destroyed and not busy and not model.busy then
			if not model.view then
				model:refresh()
			end
			refresh()
		end
	end))
	scope:track(name:GetPropertyChangedSignal("Text"):Connect(function()
		if not suppressText and opened then
			model:setName(name.Text)
			refresh()
		end
	end))
	scope:track(name.FocusLost:Connect(function(enter)
		if suppressBlur or suspendBlur or not opened or not model.draft then
			return
		end
		local ownEpoch, draft = epoch, model.draft
		local intent = capture("Commit")
		task.defer(function()
			if opened and ownEpoch == epoch and model.draft == draft and not destroyed and not busy then
				submit(intent)
			end
		end)
		if enter then
			input:hideHints()
		end
	end))
	scope:track(search:GetPropertyChangedSignal("Text"):Connect(function()
		if suppressText or not opened then
			return
		end
		query, subId, subWire = search.Text, nil, nil
		list.CanvasPosition = Vector2.zero
		refresh()
		if query == "" and model.view then
			showId(model.view.current)
		end
	end))
	local function key(keyName: string, modified: boolean): boolean
		if dialog.owns(frame) then
			return dialog.key(keyName)
		end
		if not widget.Enabled or destroyed then
			return false
		end
		if opened then
			if keyName == "Escape" then
				if model.draft then
					suppressBlur = true
					model:cancel()
					if name:IsFocused() then
						name:ReleaseFocus(false)
					end
					suppressBlur = false
					refresh()
				elseif subId or deleteId then
					subId, subWire, deleteId, deleteWire = nil, nil, nil, nil
					refresh()
				else
					close()
				end
				return true
			end
			if presentation == "Ring" and not modified then
				if keyName == "Up" or keyName == "PageUp" or keyName == "Down" or keyName == "PageDown" then
					local nextPage = math.clamp(
						ringPage + (if keyName == "Up" or keyName == "PageUp" then -1 else 1),
						1,
						math.max(1, math.ceil(#shown / 8))
					)
					if nextPage ~= ringPage then
						ringPage, ringHover = nextPage, 0
						generation += 1
						refresh()
					end
					return true
				end
				if keyName == "Return" or keyName == "KeypadEnter" or keyName == "Space" then
					local item = itemFor(if model.view then model.view.current else "classic")
					return item ~= nil and submit(capture("Create", item.id, item.wire))
				end
			end
			local enter = keyName == "Return" or keyName == "KeypadEnter"
			if
				not modified
				and (enter or keyName == "Space")
				and not name:IsFocused()
				and not search:IsFocused()
			then
				local selected = GuiService.SelectedObject
				if selected == plus then
					return submit(capture("Plus"))
				end
				if selected == save and save.Visible then
					return submit(capture("Save"))
				end
				if selected == cancel and cancel.Visible then
					return submit(capture("Cancel"))
				end
				if submenu.Visible then
					for action, control in subButtons do
						if selected == control and control.Visible and control.Active then
							return submit(
								capture(
									if action == "Delete" then "ConfirmDelete" else action,
									subId,
									subWire
								)
							)
						end
					end
				end
				for kind, control in rows do
					if selected == control then
						return selectMode(kind)
					end
				end
				for id, row in presetRows do
					if row.button.Visible then
						if selected == row.more and row.more.Active then
							return submit(capture("More", id, row.item.wire))
						end
						if
							selected == row.button
							and row.button.Active
							and canCreate(row.item, getMode())
						then
							return submit(capture("Create", id, row.item.wire))
						end
					end
				end
			end
			if enter and not modified then
				if model.draft then
					submit(capture("Commit"))
				else
					local row = presetRows[selectedId]
					if
						row
						and row.button.Visible
						and row.button.Active
						and canCreate(row.item, getMode())
					then
						submit(capture("Create", row.id, row.item.wire))
					end
				end
				return true
			end
			if name:IsFocused() then
				return false
			end
			if not modified and (keyName == "Up" or keyName == "Down") then
				local at = 0
				for i, item in shown do
					if item.id == selectedId then
						at = i
						break
					end
				end
				local nextIndex =
					math.clamp(at + (if keyName == "Down" then 1 else -1), 1, math.max(1, #shown))
				if shown[nextIndex] then
					selectedId = shown[nextIndex].id
					refresh()
					showId(selectedId)
				end
				return true
			end
			if search:IsFocused() then
				return false
			end
		end
		if modified or not (opened or input:inside(button)) then
			return false
		end
		for i, code in keys do
			if keyName == code then
				selectMode(options[i].kind)
				return true
			end
		end
		if opened and search.Visible and #keyName == 1 and string.match(keyName, "%a") then
			search:CaptureFocus()
			-- The native focused TextBox receives this event; never inject a character.
		end
		return false
	end
	scope:track(shield.InputBegan:Connect(function(event)
		if not Input.isPress(event.UserInputType) then
			return
		end
		input:blockPress(event)
		if dismissal then
			dismissal:Disconnect()
			dismissal = nil
		end
		if model.draft then
			submit(capture("Close"))
		else
			frame.Visible, overlay.Visible = false, false
			local ownEpoch = epoch
			local ownConnection: RBXScriptConnection? = nil
			ownConnection = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
				if ownEpoch ~= epoch or dismissal ~= ownConnection then
					return
				end
				if
					event.UserInputState == Enum.UserInputState.End
					or event.UserInputState == Enum.UserInputState.Cancel
				then
					close()
				end
			end)
			dismissal = ownConnection
		end
	end))
	scope:track(widget.WindowFocusReleased:Connect(close))
	scope:track(host:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		generation += 1
		unfreeze()
		if opened then
			refresh()
		end
	end))
	scope:track(button:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
		if opened then
			refresh()
		end
	end))
	for _, scroller in { body, list } do
		scope:track(scroller:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			generation += 1
			unfreeze()
			if opened then
				placeSubmenu()
				requestPictures()
			end
		end))
	end
	scope:track(GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(function()
		if opened then
			for _, row in presetRows do
				paintRow(row)
			end
		end
	end))
	scope:track(plus.MouseEnter:Connect(function()
		if plus.Active then
			plusVisual.BackgroundTransparency = 0
		end
	end))
	scope:track(plus.MouseLeave:Connect(function()
		plusVisual.BackgroundTransparency = 1
	end))
	if anchor then
		-- Launcher uses its own native key domain; share the same semantic handler.
		local previousEvent: InputObject? = nil
		local function keyboard(event: InputObject)
			if Confirm.route(input, event) then
				return
			end
			if
				event == previousEvent
				or event.UserInputType ~= Enum.UserInputType.Keyboard
				or not rail.Visible
			then
				return
			end
			previousEvent = event
			local modified = input:modified(event)
			key(event.KeyCode.Name, modified)
		end
		launcherKeyboard = keyboard
		local surfaces: { GuiObject } = { button, shield, frame, body, search, name, list, submenu }
		for _, surface in surfaces do
			scope:track(surface.InputBegan:Connect(keyboard))
		end
	end
	scope:addCleanup(function()
		close()
		destroyed, owner.closed = true, true
		for worker in jobs do
			pcall(task.cancel, worker)
		end
		table.clear(jobs)
		input.modals[shield] = nil
	end)
	pcall(function()
		local probe = Instance.new("Frame")
		probe:SetAttribute("PFXFixedPalette", true)
		probe.Parent = frame
		local palette = MasterPalette.new(probe, config.appearance or Preferences.load(nil, 0.01))
		Raster.warm(RingView.style("Inner", palette.styleName()), palette.resolve)
		probe:Destroy()
	end)
	refresh()
	return {
		press = press,
		button = button,
		newLease = newLease,
		confirmation = dialog,
		frame = frame,
		shield = shield,
		railIcons = function(pixels: number)
			if anchor then
				return
			end
			for _, op in options do
				local old = glyphs[op.kind]
				if
					old.Size ~= UDim2.fromOffset(pixels, pixels)
					or op.kind == "Emitter" and old:GetAttribute("PFXIconKind") ~= "New"
				then
					local visible = old.Visible
					old:Destroy()
					local replacement = Icons.mount(
						button,
						if op.kind == "Emitter" then "New" else "Create" .. op.kind,
						Gui.colors.muted,
						pixels
					)
					replacement.Visible = visible
					glyphs[op.kind] = replacement
				end
			end
		end,
		rows = rows,
		notice = notice,
		open = open,
		close = close,
		refresh = refresh,
		key = key,
		selectMode = selectMode,
		pointPreset = pointPreset,
		ringPoint = ringPoint,
		ring = function()
			return ring
		end,
		wheel = wheel,
		releaseAt = releaseAt,
		createLast = createLast,
		openPoint = function()
			return openPoint
		end,
		presetRows = presetRows,
		search = search,
		name = name,
		plus = plus,
		save = save,
		cancel = cancel,
		list = list,
		body = body,
		editor = editor,
		submenu = submenu,
		subButtons = subButtons,
		pictures = pictures,
		title = title,
		caption = caption,
		capture = capture,
		perform = perform,
		submit = submit,
		updatePictures = updatePictures,
		canCreateAt = function(id: string, point: Vector2): boolean
			local row = presetRows[id]
			return row ~= nil and canCreateAt(row, point)
		end,
		isBusy = function()
			return busy
		end,
		typing = function()
			return opened and (name:IsFocused() or search:IsFocused())
		end,
		isOpen = function()
			return opened
		end,
	}
end
return Menu
