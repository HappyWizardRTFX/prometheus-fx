--!strict
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Types = require(script.Parent.Parent.Shared.Types)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Commands = require(script.Parent.Parent.editor.Commands)
local Scope = require(script.Parent.Scope)
local Gui = require(script.Parent.Gui)
local NumberFormat = require(script.Parent.Parent.editor.NumberFormat)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Movement = require(script.Parent.Parent.editor.KeyMovement)
local Input = require(script.Parent.InputAdapter)
local Numeric = require(script.Parent.NumericControl)
local Draft = require(script.Parent.TextDraft)
local Edits = require(script.Parent.Parent.editor.SelectionEdits)
local Sources = require(script.Parent.Parent.Shared.curves.ValueSource)

local Inspector = {}

type Field = {
	box: TextBox,
	caption: GuiObject?,
	channel: string,
	time: boolean,
	owner: Draft.Owner?,
	keyId: string?,
	epoch: number,
	revision: number,
	initial: string,
	cancel: boolean,
	pending: boolean,
	ids: { [string]: boolean }?,
	numeric: Numeric.Control?,
	editing: boolean?,
	base: Types.Document?,
	textToken: string?,
	appliedText: string?,
}

function Inspector.new(
	inputs: { { box: TextBox, caption: GuiObject?, channel: string, time: boolean } },
	scope: Scope.Scope,
	getSession: () -> Session.Session?,
	finish: () -> (),
	perform: (Commands.Command) -> boolean,
	inputAdapter: Input.Input?,
	onEnd: (() -> ())?,
	crossing: (() -> boolean)?,
	onStart: (() -> ())?
)
	local function bounded(s: Session.Session, field: Field, value: number): number
		local curve = s.document.source.channels[field.channel]
		local center = s.document.source.channels.value
		if not curve or not center then
			return value
		end

		local key: Types.Key? = nil

		for _, k in center.keys do
			if k.id == s.activeId then
				key = k
			end
		end

		if not key then
			return value
		end

		if field.time then
			local dt = Movement.resolve(
				center,
				Edits.ids(s.selection, s.activeId),
				math.clamp(value, center.domain.min, center.domain.max) - key.t,
				not crossing or crossing(),
				nil,
				key.id
			)

			return key.t + (dt or 0)
		end

		local en = 0
		local envelope = s.document.source.channels.envelope
		if envelope then
			for _, k in envelope.keys do
				if k.id == key.id then
					en = k.value
				end
			end
		end

		if field.channel == "envelope" then
			return math.clamp(
				value,
				0,
				math.max(
					0,
					math.min(
						key.value - (ValueRange.minimum(s.definition) or -math.huge),
						(ValueRange.maximum(s.definition) or math.huge) - key.value
					)
				)
			)
		end

		local low, high = Edits.valueRange(s.definition, key.value, en, field.channel)
		return if low ~= nil and high ~= nil then math.clamp(value, low, high) else key.value
	end

	local function finishText(field: Field, cancel: boolean): boolean
		local token = field.textToken
		field.textToken = nil
		Draft.trackNumber(field.box, nil)

		local s = getSession()
		if
			token
			and s
			and Draft.owner(s) == field.owner
			and s.epoch == field.epoch
			and s.operation
			and s.operation.token == token
		then
			if cancel then
				s:cancel()
			else
				s:commit()

				if onEnd then
					onEnd()
				end
			end

			field.revision = s.revision
			return true
		end

		return false
	end

	local function discardBlank(field: Field): boolean
		if not field.textToken or field.cancel or not Draft.isBlank(field.box.Text) then
			return false
		end

		field.cancel, field.pending = true, false
		if finishText(field, true) then
			field.box.Text = field.initial
		end

		return true
	end

	local function commitDraft(field: Field, preview: boolean?): boolean
		local s = getSession()

		if
			preview
			and (not field.editing or not field.box:IsFocused() or field.cancel or not field.box.TextEditable)
		then
			return false
		end

		if not preview and discardBlank(field) then
			return true
		end

		if field.textToken and s and s.operation and s.operation.token == field.textToken then
			-- Constraint work can acknowledge a previous typed sample on a later frame.
			field.revision = s.revision
		end

		if s and field.ids and not Edits.same(field.ids, Edits.ids(s.selection, s.activeId)) then
			if preview then
				return false
			end

			finishText(field, false)
			s.message = "Text edit was not applied because the selected keys changed."
			s:emit()

			return false
		end

		local status = Draft.assess(
			field,
			if s
				then { owner = Draft.owner(s), epoch = s.epoch, revision = s.revision, keyId = s.activeId }
				else nil,
			field.box.Text
		)

		if field.textToken and (not s or not s.operation or s.operation.token ~= field.textToken) then
			field.cancel = true
			return false
		end

		if status == "Unchanged" and field.appliedText and field.appliedText ~= field.box.Text then
			status = "Changed"
		end

		if status == "Unchanged" or (status == "Changed" and field.appliedText == field.box.Text) then
			if not preview then
				finishText(field, false)
			end

			return true
		end

		if status ~= "Changed" or not s then
			if preview then
				return false
			end

			finishText(field, false)

			if status == "Stale" then
				Draft.notifyStale(
					field,
					if s
						then {
							owner = Draft.owner(s),
							epoch = s.epoch,
							revision = s.revision,
							keyId = s.activeId,
						}
						else nil,
					field.box.Text
				)
			end

			return false
		end

		local text = field.box.Text

		-- Appending an operation to the displayed number is also relative per key.
		if text:sub(1, #field.initial) == field.initial and #text > #field.initial then
			local suffix = text:sub(#field.initial + 1)
			if Arithmetic.relative(suffix) then
				text = suffix
			end
		end

		local edits, errorMessage = Edits.plan(
			field.base or s.document,
			s.definition,
			Edits.ids(s.selection, s.activeId),
			s.activeId,
			field.channel,
			field.time,
			text,
			nil,
			not crossing or crossing()
		)

		if not edits then
			if preview then
				return false
			end

			finishText(field, false)
			field.pending = true
			s.message = errorMessage or "Enter a number."
			s:emit()

			return false
		end

		local command: Commands.Command = { kind = "EditSelected", channel = field.channel, edits = edits }

		if preview or field.textToken then
			if not field.textToken then
				if s.ending then
					s:settle()
				end

				if s.operation or not s:begin() then
					return false
				end

				field.textToken = if s.operation then s.operation.token else nil
				Draft.trackNumber(field.box, function()
					discardBlank(field)
					field.cancel, field.pending, field.editing = true, false, false
					finishText(field, false)
				end)

				if onStart then
					onStart()
				end
			end

			if not s:command(command, true) then
				return false
			end

			field.revision, field.appliedText, field.pending = s.revision, field.box.Text, false

			if not preview then
				finishText(field, false)
			end

			return true
		end

		field.pending = not perform(command)
		if not field.pending then
			local active = edits[s.activeId or ""]
			field.box.Text =
				Gui.number(if active then (if field.time then active.t else active.value) or 0 else 0)
			field.initial = field.box.Text
			field.revision = s.revision
		end

		return not field.pending
	end

	local function cancelDraft(field: Field)
		field.editing = false
		finishText(field, true)
		field.cancel, field.pending = true, false
		field.box.Text = field.initial
		field.box:ReleaseFocus(false)
	end

	local fields: { Field } = {}

	for _, input in inputs do
		local field: Field = {
			box = input.box,
			caption = input.caption,
			channel = input.channel,
			time = input.time,
			owner = nil,
			keyId = nil,
			epoch = 0,
			revision = 0,
			initial = "",
			cancel = false,
			pending = false,
		}

		table.insert(fields, field)
		local control: Numeric.Control? = nil
		local dragDocument: Types.Document? = nil
		local dragValue = 0
		local dragToken: string? = nil

		scope:track(field.box.Focused:Connect(function()
			if not field.box:IsFocused() then
				return
			end

			field.editing = false
			finishText(field, false)

			if not control or not control.pressed then
				finish()
			end

			local s = getSession()
			field.owner = Draft.owner(s)
			if s and not field.pending then
				local channel = s.document.source.channels[field.channel] or s.document.source.channels.value
				if channel then
					for _, key in channel.keys do
						if key.id == s.activeId then
							local n = if field.time
								then key.t
								else if field.channel == "envelope"
										and not s.document.source.channels.envelope
									then 0
									else key.value
							field.box.Text = NumberFormat.focus(n)

							break
						end
					end
				end
			end

			field.keyId = if s then s.activeId else nil
			field.epoch = if s then s.epoch else 0
			field.revision = if s then s.revision else 0
			field.initial = field.box.Text
			field.cancel = false
			field.pending = false
			field.ids = if s then Edits.ids(s.selection, s.activeId) else nil
			field.base = if s then s.document else nil
			field.editing, field.appliedText = true, nil
		end))

		scope:track(field.box:GetPropertyChangedSignal("Text"):Connect(function()
			if field.editing then
				commitDraft(field, true)
			end
		end))

		scope:track(field.box.InputBegan:Connect(function(event)
			if event.KeyCode == Enum.KeyCode.Escape then
				cancelDraft(field)
			end
		end))

		scope:track(field.box.FocusLost:Connect(function(_, cause)
			if field.box:IsFocused() then
				return
			end

			field.editing = false
			if Draft.cancelForLoss(field, if cause then cause.KeyCode else nil) then
				cancelDraft(field)
				return
			end

			commitDraft(field)
			field.base = nil
		end))

		scope:addCleanup(function()
			finishText(field, true)
		end)

		if inputAdapter then
			control = Numeric.attach(field.box, inputAdapter, scope, {
				wheel = {
					hoverColor = Gui.tint("selectedStroke", Gui.colors.accent),
					showFocusStroke = true,

					steps = function()
						local s = getSession()
						local step = if field.time
							then 0.01
							else if s then s.definition.wheelStep or 0.1 else 0.1

						return { base = step, shift = step * 10, ctrl = step / 10 }
					end,

					prepare = function()
						if field.box:IsFocused() or field.pending then
							if not commitDraft(field) then
								return false
							end

							field.cancel = true
							field.box:ReleaseFocus(false)
						end

						local s = getSession()
						if s and s.ending then
							s:settle()
						end

						return s ~= nil and not s.ending
					end,

					valid = function()
						local s = getSession()

						return s ~= nil
							and Draft.owner(s) == field.owner
							and s.epoch == field.epoch
							and s.activeId == field.keyId
							and s.operation ~= nil
							and s.operation.token == dragToken
					end,

					pending = function()
						local s = getSession()
						return s ~= nil and s.constraintWork ~= nil
					end,
				},
				caption = input.caption,

				read = function()
					local s = getSession()
					if
						not s
						or not s.activeId
						or (field.channel == "envelope" and s.definition.envelopeHint)
					then
						return nil
					end

					local c = s.document.source.channels[field.channel]
					if not c and field.channel == "envelope" then
						return 0
					end

					if c then
						for _, k in c.keys do
							if k.id == s.activeId then
								return if field.time then k.t else k.value
							end
						end
					end

					return nil
				end,

				step = function()
					local m = inputAdapter.modifiers

					return if not field.time
							and MouseGestures.held("coarseDrag", inputAdapter.mouseSettings, m)
						then 0.1
						else 0.01
				end,

				steps = if field.time then { 0.25, 0.1, 0.01, 0.001 } else nil,
				initialStep = if field.time then 0.01 else nil,

				clamp = function(n)
					local s = getSession()
					return if s then bounded(s, field, n) else n
				end,

				beforeDrag = function()
					field.cancel = true
					field.box:ReleaseFocus(false)
				end,

				begin = function()
					local s = getSession()
					if not s or not s:begin() then
						return false
					end

					if onStart then
						onStart()
					end

					field.owner = Draft.owner(s)
					field.keyId = if s then s.activeId else nil
					field.epoch = if s then s.epoch else 0
					field.ids = if s then Edits.ids(s.selection, s.activeId) else nil
					dragDocument = if s then Sources.copyDocument(s.document) else nil

					if s then
						local channel = s.document.source.channels[field.channel]
							or s.document.source.channels.value
						for _, key in channel.keys do
							if key.id == s.activeId then
								dragValue = if field.time
									then key.t
									else if field.channel == "envelope"
											and not s.document.source.channels.envelope
										then 0
										else key.value
							end
						end
					end

					dragToken = if s.operation then s.operation.token else nil
					return true
				end,

				change = function(n)
					local s = getSession()
					if
						not s
						or Draft.owner(s) ~= field.owner
						or s.epoch ~= field.epoch
						or s.activeId ~= field.keyId
						or not dragDocument
						or not field.ids
						or not Edits.same(field.ids, Edits.ids(s.selection, s.activeId))
					then
						return false
					end

					local edits, err = Edits.plan(
						dragDocument,
						s.definition,
						field.ids,
						s.activeId,
						field.channel,
						field.time,
						nil,
						n - dragValue,
						not crossing or crossing()
					)

					if not edits then
						s.message = err or "Edit could not be applied."
						return false
					end

					return s:queueGesture({ kind = "EditSelected", channel = field.channel, edits = edits })
				end,

				finish = function(cancel)
					local s = getSession()
					if
						s
						and Draft.owner(s) == field.owner
						and s.epoch == field.epoch
						and s.operation
						and s.operation.token == dragToken
					then
						if cancel then
							s:cancel()
						else
							s:commit()

							if onEnd then
								onEnd()
							end
						end
					end

					field.cancel = false
					field.pending = false
					dragDocument = nil
				end,
			})

			field.numeric = control
		end
	end

	local function typing(): boolean
		for _, f in fields do
			if f.box:IsFocused() then
				return true
			end
		end

		return false
	end

	local function render()
		local s = getSession()
		local active: Types.Key? = nil

		if s and s:view().source.channels.value then
			for _, k in s:view().source.channels.value.keys do
				if k.id == s.activeId then
					active = k
				end
			end
		end

		for _, f in fields do
			local envelopeHint = if s and f.channel == "envelope" then s.definition.envelopeHint else nil

			if f.channel == "envelope" then
				f.box:SetAttribute("Hint", envelopeHint)
				local disabled = envelopeHint ~= nil
				if (f.box:GetAttribute("PFXDisabledInk") == true) ~= disabled then
					f.box:SetAttribute("PFXDisabledInk", if disabled then true else nil)
					f.box.TextTransparency = if disabled then 0.55 else 0
					local caption = f.caption
					if caption and caption:IsA("TextLabel") then
						caption:SetAttribute("PFXDisabledInk", if disabled then true else nil)
						caption.TextTransparency = f.box.TextTransparency
					end
				end

				if disabled then
					f.pending = false
					f.box.TextEditable = false
					f.box.Text = "--"

					continue
				end
			end

			f.box.TextEditable = s ~= nil
				and active ~= nil
				and s:isEditable()
				and f.box:GetAttribute("NumericCapture") ~= true
				and not envelopeHint
			if
				f.box:IsFocused()
				or (f.editing and s == f.owner and s and s.epoch == f.epoch and s.activeId == f.keyId)
			then
				continue
			end

			if
				f.pending
				and s == f.owner
				and s
				and s.epoch == f.epoch
				and s.revision == f.revision
				and s.activeId == f.keyId
				and (not f.ids or Edits.same(f.ids, Edits.ids(s.selection, s.activeId)))
			then
				continue
			end

			f.pending = false
			local n: number? = nil

			if active and s then
				if f.time then
					n = active.t
				else
					local c = s:view().source.channels[f.channel]
					if not c and f.channel == "envelope" then
						n = 0
					end

					if c then
						for _, k in c.keys do
							if k.id == active.id then
								n = k.value
								break
							end
						end
					end
				end
			end

			f.box.Text = if n then Gui.number(n) else "--"
		end
	end

	return {
		render = render,
		typing = typing,
		fields = fields,
		commitDraft = commitDraft,
		cancelDraft = cancelDraft,
	}
end

return Inspector
