--!strict
local Scope = require(script.Parent.Scope)
local NumberFormat = require(script.Parent.Parent.editor.NumberFormat)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)

local Draft = {}
local activeNumbers: { [TextBox]: () -> () } = {}

function Draft.isBlank(text: string): boolean
	return string.match(text, "^%s*$") ~= nil
end

function Draft.trackNumber(box: TextBox, finish: (() -> ())?)
	if finish then
		activeNumbers[box] = finish
	else
		activeNumbers[box] = nil
	end
end

-- Studio can replace a target before it delivers a deferred FocusLost.
-- Seal only acknowledged previews on controls belonging to this widget.
function Draft.finishNumbers(host: Instance)
	for box, finish in activeNumbers do
		if box:IsDescendantOf(host) then
			finish()
		end
	end
end

export type Owner = { closed: boolean, message: string, emit: (any) -> () }

-- Luau's pinned solver does not structurally flatten class metatables.
-- Preserve the actual owner identity at this single class/interface boundary.
function Draft.owner(value: any): Owner?
	return value
end

export type Lease = {
	owner: Owner?,
	epoch: number,
	revision: number,
	keyId: string?,
	initial: string,
	cancel: boolean,
	pending: boolean,
}

export type Context = { owner: Owner?, epoch: number, revision: number, keyId: string? }

function Draft.assess(lease: Lease, current: Context?, text: string): string
	if lease.cancel then
		return "Cancelled"
	end

	if
		not current
		or not current.owner
		or current.owner ~= lease.owner
		or current.epoch ~= lease.epoch
		or current.keyId ~= lease.keyId
		or current.owner.closed
	then
		return "Stale"
	end

	if text == lease.initial then
		return "Unchanged"
	end

	if current.revision ~= lease.revision then
		return "Stale"
	end

	return "Changed"
end

function Draft.cancelForLoss(lease: Lease, key: Enum.KeyCode?): boolean
	if key == Enum.KeyCode.Escape then
		lease.cancel, lease.pending = true, false
		return true
	end

	return false
end

function Draft.notifyStale(lease: Lease, current: Context?, text: string)
	if text == lease.initial or lease.cancel then
		return
	end

	local owner = if current and current.owner then current.owner else lease.owner
	if owner and not owner.closed then
		owner.message = "Text edit was not applied because the target or field changed."
		owner:emit()
	end
end

export type LiveNumber = {
	read: () -> number?,
	begin: () -> boolean,
	change: (number) -> boolean,
	finish: (boolean) -> (),
	clamp: (number) -> number,
}

function Draft.bind(
	box: TextBox,
	scope: Scope.Scope,
	context: () -> Context?,
	apply: (string, string?) -> boolean,
	read: (() -> number?)?,
	focusQuantum: (() -> number)?,
	blankOnFocus: (() -> boolean)?
)
	local lease: Lease =
		{ owner = nil, epoch = 0, revision = 0, keyId = nil, initial = "", cancel = false, pending = false }

	local editing, writing, started = false, false, false
	local live: LiveNumber? = nil
	local baseline: number? = nil
	local appliedText: string? = nil

	local function finishLive(cancel: boolean)
		if started and live then
			started = false
			Draft.trackNumber(box, nil)
			live.finish(cancel)
		end
	end

	local function capture()
		local c = context()
		lease.owner = if c then c.owner else nil
		lease.epoch = if c then c.epoch else 0
		lease.revision = if c then c.revision else 0
		lease.keyId = if c then c.keyId else nil
		lease.initial = box.Text

		baseline = if live then live.read() else nil
		appliedText = nil
		lease.cancel = false
		lease.pending = false
	end

	local function sameTarget(c: Context?): boolean
		return c ~= nil
			and c.owner ~= nil
			and c.owner == lease.owner
			and not c.owner.closed
			and c.epoch == lease.epoch
			and c.keyId == lease.keyId
	end

	local function ownsRevision(): boolean
		local c = context()
		return c ~= nil and sameTarget(c) and c.revision == lease.revision
	end

	local function discardBlank(): boolean
		if not started or not Draft.isBlank(box.Text) or not ownsRevision() then
			return false
		end

		lease.cancel, lease.pending = true, false
		finishLive(true)

		if sameTarget(context()) then
			box.Text = lease.initial
		end

		return true
	end

	local function preview(): boolean
		local port, c, text = live, context(), box.Text
		if
			not port
			or writing
			or lease.cancel
			or not c
			or not sameTarget(c)
			or c.revision ~= lease.revision
		then
			return false
		end

		if text == appliedText or (not started and text == lease.initial) then
			return true
		end

		if baseline == nil and (Arithmetic.relative(text) or Arithmetic.usesCurrent(text)) then
			return false
		end

		local n = Arithmetic.evaluate(text, baseline)
		if n == nil then
			return false
		end

		n = port.clamp(n)

		if not started then
			if not port.begin() then
				return false
			end

			started = true
			Draft.trackNumber(box, function()
				discardBlank()
				lease.cancel, lease.pending, editing = true, false, false
				finishLive(false)
			end)
		end

		writing = true
		local accepted = port.change(n)
		local after = context()
		if accepted and after and sameTarget(after) then
			lease.revision = after.revision
			appliedText = text
			lease.pending = false
		end

		writing = false
		return accepted
	end

	local function commit(): boolean
		if writing then
			return true
		end

		local c = context()

		if live and editing and not lease.cancel and (started or box.Text ~= lease.initial) then
			if discardBlank() then
				return true
			end

			if preview() then
				finishLive(false)
				capture()
				return true
			end

			if started then
				-- Keep the last valid preview and release its native history
				-- recording even if the owner tabs away with incomplete text.
				finishLive(false)
				c = context()
			end
		end

		local status = Draft.assess(lease, c, box.Text)
		if status == "Unchanged" then
			return true
		end

		if status ~= "Changed" then
			if status == "Stale" then
				Draft.notifyStale(lease, c, box.Text)
			end

			return false
		end

		lease.pending = not apply(box.Text, lease.keyId)
		if not lease.pending then
			capture()
		end

		return not lease.pending
	end

	scope:track(box:GetPropertyChangedSignal("Text"):Connect(function()
		if live and editing and box:IsFocused() and box.TextEditable then
			preview()
		end
	end))

	scope:track(box.Focused:Connect(function()
		if not box:IsFocused() then
			return
		end

		editing = false
		finishLive(false)

		if lease.pending and Draft.assess(lease, context(), box.Text) ~= "Stale" then
			editing = true
			return
		end

		if blankOnFocus and blankOnFocus() then
			box.Text = ""
		else
			local value = if read then read() else nil
			if value ~= nil then
				box.Text = NumberFormat.focus(value, if focusQuantum then focusQuantum() else nil)
			end
		end

		capture()
		editing = true
	end))

	scope:track(box.InputBegan:Connect(function(e)
		if e.KeyCode == Enum.KeyCode.Escape then
			lease.cancel, lease.pending = true, false
			finishLive(ownsRevision())
			box.Text = lease.initial
			box:ReleaseFocus(false)
		end
	end))

	scope:track(box.FocusLost:Connect(function(_, cause)
		if box:IsFocused() then
			return
		end

		if Draft.cancelForLoss(lease, if cause then cause.KeyCode else nil) or lease.cancel then
			editing = false
			finishLive(ownsRevision())

			if sameTarget(context()) then
				box.Text = lease.initial
			end

			return
		end

		commit()
		editing = false
	end))

	scope:addCleanup(function()
		finishLive(ownsRevision())
	end)

	return {
		enableLive = function(port: LiveNumber)
			live = port
		end,

		lease = lease,
		capture = capture,
		commit = commit,

		editing = function()
			-- IsFocused becomes false before a deferred FocusLost callback runs.
			-- Keep that valid lease's text until the callback has consumed it.
			return editing and not lease.cancel and Draft.assess(lease, context(), box.Text) ~= "Stale"
		end,

		retain = function()
			return lease.pending and Draft.assess(lease, context(), box.Text) ~= "Stale"
		end,

		cancel = function()
			editing = false
			lease.cancel = true
			lease.pending = false
			finishLive(ownsRevision())
		end,
	}
end

return Draft
