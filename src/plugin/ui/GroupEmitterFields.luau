--!strict
-- One lazy group-row editor, native binding and disposable content scope.
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local TrackFields = require(script.Parent.TrackFields)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Model = require(script.Parent.Parent.studio.SpawnModel)

local Fields = {}
function Fields.new(
	parent: Instance,
	input: Input.Input,
	target: Instance,
	hint: (GuiObject, string, Scope.Scope?) -> (),
	changed: () -> (),
	committed: () -> ()
)
	local editor = Gui.frame(parent, {
		Name = "Fields",
		Size = UDim2.new(1, -32, 0, 0),
		BackgroundColor3 = Gui.tint("insetField", Gui.colors.groupFields),
	})
	Gui.corner(editor, 7)

	local editorScope = Scope.new()
	local editors: { { label: TextLabel, fields: any } } = {}

	-- Nil until the first render, so an emitter without tracks still gets its message.
	local editorKey: string? = nil
	local closed = false
	local fieldsBinding = Binding.new({
		changed = function()
			if not closed then
				changed()
			end
		end,
	})
	fieldsBinding:bind(target)

	local revision = fieldsBinding.commitRevision
	local secondary = Gui.colors.groupSecondary
	local ports = { hint = hint }
	local queue = changed
	local function render(): number
		if closed then
			return 0
		end

		fieldsBinding:refresh()
		local updated = fieldsBinding.commitRevision
		if updated > revision then
			revision = updated
			committed()
		end

		local c = fieldsBinding.config
		local tracks: { string | number } = {}

		if c then
			if c.stream then
				table.insert(tracks, "stream")

				if c.moreStreams then
					for i = 1, #c.moreStreams do
						table.insert(tracks, "stream" .. tostring(i + 1))
					end
				end
			end

			for i in c.bursts do
				table.insert(tracks, i)
			end
		end

		local ids = {}

		for _, track in tracks do
			table.insert(ids, fieldsBinding:trackId(track) or "missing")
		end

		-- An emitter that cannot be read and one without tracks need different messages.
		local key = if c then table.concat(ids, ",") else "unreadable"
		if key ~= editorKey then
			editorKey = key
			editorScope:destroy()
			editorScope = Scope.new()

			for _, child in editor:GetChildren() do
				if not child:IsA("UICorner") then
					child:Destroy()
				end
			end

			table.clear(editors)

			if #tracks == 0 then
				local legacy = Gui.label(editor, {
					Name = "Legacy",
					Text = if c
						then "No Stream or Burst yet. Open the Emitter tab to add one."
						else "Open in the Emitter tab to update this emitter.",
					Position = UDim2.fromOffset(10, 6),
					Size = UDim2.new(1, -20, 0, 20),
					TextSize = 11,
					TextColor3 = secondary,
				})
				table.insert(editors, { label = legacy, fields = nil })
			end

			local streams = Model.streamCount(c)
			local bursts = if c then #c.bursts else 0

			for _, track in tracks do
				local streamIndex = Model.streamNumber(track)
				local label = Gui.label(editor, {
					Name = "Track",
					Text = if streamIndex
						then (if not fieldsBinding.controlled
							then "Rate"
							else if streams > 1 then "Stream " .. tostring(streamIndex) else "Stream")
						else if bursts > 1 then "Burst " .. tostring(track) else "Burst",
					Size = UDim2.new(1, -20, 0, 16),
					TextSize = 10,
					Font = Enum.Font.GothamMedium,
					TextColor3 = secondary,
				})

				local owned = track
				local fields = TrackFields.new(editor, editorScope, input, fieldsBinding, {
					track = function()
						return owned
					end,

					eye = false,

					hint = function(button: TextButton, text: string)
						ports.hint(button, text, editorScope)
					end,

					changed = queue,
					start = false,
				})

				table.insert(editors, { label = label, fields = fields })
			end

			editorScope:track(editor:GetPropertyChangedSignal("AbsoluteSize"):Connect(queue))
		end

		editor.Visible = true
		local y = 6

		for _, item in editors do
			item.label.Position = UDim2.fromOffset(10, y)
			if item.fields then
				item.fields.root.Position = UDim2.fromOffset(10, y + 16)
				item.fields.root.Size = UDim2.new(1, -20, 0, item.fields.root.Size.Y.Offset)
				local h = item.fields.render()
				y += 16 + h + 8
			else
				y += 26
			end
		end

		return y
	end

	return {
		frame = editor,
		binding = fieldsBinding,
		render = render,

		editors = function()
			return editors
		end,

		destroy = function()
			if closed then
				return
			end

			closed = true
			editorScope:destroy()
			fieldsBinding:close()
			editor:Destroy()
		end,
	}
end

return Fields
