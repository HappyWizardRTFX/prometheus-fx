--!strict
-- Typing or pasting a texture address.
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)
local Context = require(script.Parent.Context)

local AddressField = {}

-- Connects the field.
function AddressField.create(editor: Context.Context)
	local scope = editor.scope
	local input = editor.input
	local uri = editor.uri
	local emitterUri = editor.emitterUri
	local contextIsCurrent = editor.contextIsCurrent
	local applyId = editor.applyId

	editor.uriBefore = ""
	editor.edit = nil
	local function beginEdit()
		editor.idRequest += 1
		editor.pendingLookup, editor.edit, editor.idNote = nil, nil, ""
		local context = editor.captureContext()

		editor.imports.deselect()
		local shown = if editor.previewRecentId ~= nil
			then TextureId.uri(editor.previewRecentId)
			else emitterUri()
		editor.uriBefore = shown

		if uri.Text ~= shown then
			uri.Text = shown
		end

		editor.edit = { context = context, initial = shown, changed = false }
	end

	local function explicitId(id: Context.TextureRef, context: Context.TargetContext): boolean
		return context.members ~= nil or id ~= TextureId.current(context.target)
	end

	scope:track(uri.Focused:Connect(function()
		if not editor.edit and uri:IsFocused() then
			beginEdit()
		end
	end))

	scope:track(uri:GetPropertyChangedSignal("Text"):Connect(function()
		local before, text = editor.uriBefore, uri.Text
		editor.uriBefore = text
		local draft = editor.edit
		if before == text or not draft or not uri:IsFocused() or not contextIsCurrent(draft.context) then
			return
		end

		draft.changed = true

		-- A paste applies at once. Typing and deleting wait for focus loss.
		local id = TextureId.pasted(before, text)
		if id and explicitId(id, draft.context) then
			editor.edit = nil
			uri:ReleaseFocus(false)
			applyId(id, nil, draft.context)
		end
	end))

	scope:track(uri.FocusLost:Connect(function(enterPressed: boolean, cause: InputObject?)
		if uri:IsFocused() then
			return
		end

		local draft = editor.edit
		editor.edit = nil

		if
			not draft
			or not contextIsCurrent(draft.context)
			or (cause and cause.KeyCode == Enum.KeyCode.Escape)
		then
			editor.repaint()
			return
		end

		local text = uri.Text
		if draft.changed or text ~= draft.initial or (enterPressed and editor.previewRecentId ~= nil) then
			local id = TextureId.parse(text)
			if id then
				if explicitId(id, draft.context) then
					applyId(id, nil, draft.context)
				end
			elseif text ~= "" and text ~= emitterUri() then
				editor.idNote = "Not a Roblox image ID or link."
			end
		end

		editor.repaint()
	end))

	-- RMB: select the whole ID. Prepare the text first, so a late Focused event
	-- cannot reset the selection; while already editing, keep what was typed.
	local function selectAllId(): boolean
		if not editor.contextTarget then
			return false
		end

		if not uri:IsFocused() or not editor.edit or not contextIsCurrent(editor.edit.context) then
			beginEdit()
		end

		uri:CaptureFocus()
		uri.SelectionStart, uri.CursorPosition = 1, #uri.Text + 1
		return true
	end
	editor.selectAllId = selectAllId

	scope:track(uri.InputBegan:Connect(function(event)
		if input:matches("textureID", event, nil, uri) and not input:isBlocked(event, uri) then
			selectAllId()
		end
	end))
end

return AddressField
