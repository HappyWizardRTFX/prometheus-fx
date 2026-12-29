--!strict
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)

local Action = {}
-- Button notifications may arrive after selection or popup ownership changes.
-- Capture the existing Session/Draft context at press, then validate at release.
function Action.bind(
	button: TextButton,
	scope: Scope.Scope,
	input: Input.Input,
	context: () -> Draft.Context?,
	generation: () -> number,
	before: (boolean) -> boolean,
	run: () -> boolean?,
	right: (() -> boolean?)?,
	allowPress: ((InputObject) -> boolean)?,
	gestureId: string?,
	releaseGate: (() -> boolean)?
)
	local revisionOwner: Instance? = button.Parent
	while revisionOwner and revisionOwner:GetAttribute("PFXActionRevision") == nil do
		revisionOwner = revisionOwner.Parent
	end

	type Lease = { context: Draft.Context, generation: number, layoutRevision: number?, right: boolean }

	local pending: Lease? = nil
	local ending: RBXScriptConnection? = nil
	local activate: (boolean?) -> boolean

	local function disconnectEnd()
		if ending then
			ending:Disconnect()
			ending = nil
		end
	end

	scope:addCleanup(disconnectEnd)

	local function press(event: InputObject)
		if allowPress and not allowPress(event) then
			pending = nil
			return
		end

		local isRight: boolean = if gestureId
			then input:matches(gestureId, event, nil, button)
			else Input.isButton(event, "Right")

		local keyboard = event.UserInputType == Enum.UserInputType.Keyboard
			and (
				event.KeyCode == Enum.KeyCode.Space
				or event.KeyCode == Enum.KeyCode.Return
				or event.KeyCode == Enum.KeyCode.KeypadEnter
			)
		if
			(Input.isButton(event, "Middle") and not isRight)
			or (gestureId ~= nil and not isRight and not keyboard and not Input.isButton(event, "Left"))
			or (not Input.isPress(event.UserInputType) and not keyboard)
			or not button.Active
			or input:isBlocked(event, button)
		then
			return
		end

		pending = nil

		if not before(isRight) then
			return
		end

		local current = context()
		if current then
			local lease: Lease = {
				context = current,
				generation = generation(),
				layoutRevision = if revisionOwner
					then revisionOwner:GetAttribute("PFXActionRevision") :: number
					else nil,
				right = isRight,
			}
			pending = lease

			if isRight and gestureId then
				disconnectEnd()
				ending = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
					if event.UserInputState == Enum.UserInputState.End then
						if input:inside(button) then
							activate(true)
						else
							pending = nil
							disconnectEnd()
						end
					elseif event.UserInputState == Enum.UserInputState.Cancel then
						pending = nil
						disconnectEnd()
					end
				end)
			end
		end
	end

	activate = function(isRight: boolean?): boolean
		disconnectEnd()
		local lease = pending
		pending = nil

		if
			not lease
			or scope.destroyed
			or not button.Parent
			or not button.Active
			or not input.widget.Enabled
			or input:modalBlocked(button)
			or lease.right ~= (isRight == true)
			or (
				revisionOwner ~= nil
				and revisionOwner:GetAttribute("PFXActionRevision") ~= lease.layoutRevision
			)
		then
			return false
		end

		if releaseGate and not releaseGate() then
			return false
		end

		if scope.destroyed or not button.Parent or not button.Active or generation() ~= lease.generation then
			return false
		end

		local ancestor: Instance? = button
		while ancestor do
			if ancestor:IsA("GuiObject") and not ancestor.Visible then
				return false
			end

			ancestor = ancestor.Parent
		end

		local current = context()
		local old = lease.context
		if
			not current
			or current.owner ~= old.owner
			or current.epoch ~= old.epoch
			or current.revision ~= old.revision
			or current.keyId ~= old.keyId
			or (old.owner and old.owner.closed)
		then
			return false
		end

		if isRight then
			return right ~= nil and right() ~= false
		end

		return run() ~= false
	end

	scope:track(button.InputBegan:Connect(press))
	scope:track(button.Activated:Connect(function()
		activate(if gestureId and pending and pending.right then true else false)
	end))

	if right then
		scope:track(Input.rightClickSignal(button):Connect(function()
			activate(true)
		end))
	end

	-- A command has no pointer lease. Settle the active draft and confirm that
	-- the same target still owns the operation before using the shared handler.
	local function invoke(): boolean
		if scope.destroyed or not button.Parent or not button.Active or not input.widget.Enabled then
			return false
		end

		local origin = context()
		if not origin or not before(false) then
			return false
		end

		local current = context()
		if
			not current
			or origin.owner ~= current.owner
			or origin.epoch ~= current.epoch
			or origin.keyId ~= current.keyId
			or (current.owner and current.owner.closed)
			or not button.Active
			or (releaseGate and not releaseGate())
		then
			return false
		end

		return run() ~= false
	end

	return { press = press, activate = activate, invoke = invoke }
end

return Action
