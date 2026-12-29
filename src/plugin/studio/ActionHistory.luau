--!strict
local Scope = require(script.Parent.Parent.ui.Scope)
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Native = game:GetService("ChangeHistoryService")

local History = {}
local HISTORY_LIMIT = 256
local committed: { [(string, string?, any?) -> ()]: boolean } = {}
local publishing: { [string]: boolean } = {}

function History.onCommitted(listener: (string, string?, any?) -> ()): () -> ()
	committed[listener] = true
	return function()
		committed[listener] = nil
	end
end

local function undoHead(): string?
	local can, label = Native:GetCanUndo()
	return if can then tostring(label) else nil
end

-- Native recording signals may be deferred. Publish our completed writes before
-- another command can ask for Undo; the native signal is deduplicated by token.
function History.finishRecording(
	token: string,
	operation: Enum.FinishRecordingOperation,
	expectedName: string?,
	confirmedChange: boolean?,
	owner: any?
)
	local before = undoHead()
	publishing[token] = true
	local finished, problem = pcall(Native.FinishRecording, Native, token, operation)

	publishing[token] = nil

	if not finished then
		error(problem, 0)
	end

	if operation == Enum.FinishRecordingOperation.Commit then
		local after = undoHead()

		-- An empty Commit emits a receipt with the old head still in place.
		-- A verified scene mutation can reuse an internal name owned by its producer.
		local published = if (if confirmedChange == nil then after ~= before else confirmedChange)
				and (not expectedName or after == expectedName)
			then after
			else nil

		for notify in committed do
			local delivered, issue = pcall(function()
				notify(token, published, owner)
				return true
			end)
			if not delivered then
				warn("PFX history notification failed: " .. ErrorText.clean(issue))
			end
		end
	end
end

type Step = {
	label: string,
	undo: () -> boolean,
	redo: () -> boolean,
	scene: boolean?,
	tracked: boolean?,
	priorLabel: string?,
	valid: ((boolean) -> boolean)?,
}

type Replay = { name: string }

local function push<T>(list: { T }, value: T)
	table.insert(list, value)

	if #list > HISTORY_LIMIT then
		table.remove(list, 1)
	end
end

local function remember(names: { [string]: boolean }, order: { string }, name: string)
	if names[name] then
		return
	end

	if #order >= HISTORY_LIMIT then
		local expired = table.remove(order, 1)
		if expired then
			names[expired] = nil
		end
	end

	names[name] = true
	table.insert(order, name)
end

function History.new(scope: Scope.Scope)
	local past: { Step }, future: { Step } = {}, {}
	local nativeGuards: { [string]: (boolean) -> (boolean, (() -> ())?) } = {}
	local recordedDuringReplay: { Step } = {}
	local closed, busy = false, false
	local pendingUndo: { Replay }, pendingRedo: { Replay } = {}, {}
	local seen: { [string]: boolean } = {}
	local awaitingReceipt: { [string]: boolean } = {}
	local seenOrder: { string }, receiptOrder: { string } = {}, {}
	local observedHead = undoHead()

	local function record(step: Step)
		if closed then
			return
		end

		if busy then
			push(recordedDuringReplay, step)
			return
		end

		table.clear(future)
		push(past, step)
	end

	local function sceneStep(label: string): Step
		local function native(redo: boolean): boolean
			local can, head

			if redo then
				can, head = Native:GetCanRedo()
			else
				can, head = Native:GetCanUndo()
			end

			if not can then
				return false
			end

			local rollback: (() -> ())? = nil
			local guard = nativeGuards[label]
			if guard then
				if head ~= label then
					return false
				end

				local ready, revert = guard(redo)
				if not ready then
					return false
				end

				rollback = revert
			end

			local current, currentHead = (if redo then Native.GetCanRedo else Native.GetCanUndo)(Native)
			if not current or currentHead ~= head then
				if rollback then
					rollback()
				end

				return false
			end

			local queue = if redo then pendingRedo else pendingUndo
			local entry = { name = tostring(head) }
			push(queue, entry)

			local ok = pcall(function()
				if redo then
					Native:Redo()
				else
					Native:Undo()
				end
			end)

			if not ok then
				local index = table.find(queue, entry)
				if index then
					table.remove(queue, index)
				end

				if rollback then
					rollback()
				end
			end

			return ok
		end

		return {
			label = label,
			scene = true,

			undo = function()
				return native(false)
			end,

			redo = function()
				return native(true)
			end,
		}
	end

	local function addHead(head: string)
		local step = sceneStep(head)
		step.priorLabel, step.tracked = observedHead, true
		record(step)
		observedHead = head
	end

	local function discover(head: string?)
		if head and head ~= observedHead then
			remember(awaitingReceipt, receiptOrder, head)
			addHead(head)
		end

		observedHead = head
	end

	local function reveal(step: Step, head: string?, position: number)
		if not step.tracked or not head or head == step.priorLabel then
			return
		end

		-- Earlier external commits can be buried before a deferred callback.
		-- Recover a newly exposed head at the position of the scene just undone.
		for index = position - 1, 1, -1 do
			if past[index].scene and past[index].label == head then
				return
			end
		end

		local exposed = sceneStep(head)
		exposed.priorLabel, exposed.tracked = step.priorLabel, true
		table.insert(past, position, exposed)

		if #past > HISTORY_LIMIT then
			table.remove(past, 1)
		end
	end

	local function run(redo: boolean, expected: Step?): boolean
		if closed or busy then
			return false
		end

		local from, to = if redo then future else past, if redo then past else future
		discover(undoHead())
		local step = from[#from]
		while not expected and step and step.valid and not step.valid(redo) do
			table.remove(from)
			step = from[#from]
		end

		if expected and step ~= expected then
			return false
		end

		if not step and not redo then
			local can, label = Native:GetCanUndo()
			if can then
				step = sceneStep(tostring(label))
				push(from, step)
			end
		end

		if not step then
			return false
		end

		busy = true
		local ok, applied = pcall(if redo then step.redo else step.undo)
		busy = false

		if closed then
			return false
		end

		if
			not expected
			and ok
			and not applied
			and from[#from] == step
			and #recordedDuringReplay == 0
			and step.valid
			and not step.valid(redo)
		then
			-- A checked replay can discover peer state that was unavailable before it yielded.
			table.remove(from)
			return run(redo)
		end

		if ok and applied then
			local head = undoHead()
			if not redo and step.scene and head == step.label and step.priorLabel ~= head then
				-- A legacy SetWaypoint can reuse the visible name of the recording.
				-- Its undo just exposed the known recording, which still belongs in past.
				local moved = sceneStep(step.label)
				moved.priorLabel = head
				push(to, moved)
			else
				table.remove(from)
				push(to, step)

				if not redo and step.scene then
					reveal(step, head, #past + 1)
				end
			end

			if step.scene then
				observedHead = head
			end
		end

		for _, later in recordedDuringReplay do
			record(later)
		end

		table.clear(recordedDuringReplay)
		return ok and applied == true
	end

	local function addScene(token: string?, label: string?)
		if token and seen[token] then
			return
		end

		if token then
			remember(seen, seenOrder, token)
		end

		-- GetCanUndo reports the internal recording name. Discovering that
		-- same head through a local edit and its receipt creates one step.
		if label and awaitingReceipt[label] then
			awaitingReceipt[label] = nil
			local index = table.find(receiptOrder, label)
			if index then
				table.remove(receiptOrder, index)
			end
		elseif label and label == undoHead() then
			addHead(label)
		end
	end

	local instance: any = nil
	local function completed(token: string, label: string?, owner: any?)
		if owner ~= nil and owner ~= instance then
			remember(seen, seenOrder, token)
			observedHead = undoHead()
			return
		end

		addScene(token, label)
	end

	local disconnectCommitted = History.onCommitted(completed)

	scope:track(Native.OnRecordingFinished:Connect(function(name, _display, token, operation)
		if operation == Enum.FinishRecordingOperation.Commit and not (token and publishing[token]) then
			addScene(token, name)
		end
	end))

	local function external(redo: boolean, label: string)
		local queue = if redo then pendingRedo else pendingUndo
		if queue[1] and queue[1].name == label then
			table.remove(queue, 1)
			return
		end

		local from, to = if redo then future else past, if redo then past else future
		for index = #from, 1, -1 do
			if from[index].scene then
				local head = undoHead()
				if
					from[index].label == label and (redo or head ~= label or from[index].priorLabel == head)
				then
					observedHead = head
					local moved = from[index]
					table.remove(from, index)
					push(to, moved)

					if not redo then
						reveal(moved, head, index)
					end

					return
				end

				break
			end
		end

		-- SetWaypoint does not emit OnRecordingFinished. Its native move still
		-- belongs on the destination stack, leaving the known source step intact.
		local moved = sceneStep(label)
		moved.priorLabel = if redo then observedHead else undoHead()
		push(to, moved)
		observedHead = undoHead()
	end

	scope:track(Native.OnUndo:Connect(function(label)
		external(false, label)
	end))

	scope:track(Native.OnRedo:Connect(function(label)
		external(true, label)
	end))

	scope:addCleanup(function()
		closed = true
		disconnectCommitted()
		table.clear(seen)
		table.clear(seenOrder)
		table.clear(awaitingReceipt)
		table.clear(receiptOrder)
		table.clear(pendingUndo)
		table.clear(pendingRedo)
		table.clear(recordedDuringReplay)
		table.clear(past)
		table.clear(future)
	end)

	instance = {
		guardNative = function(label: string, prepare: (boolean) -> (boolean, (() -> ())?))
			nativeGuards[label] = prepare
		end,

		record = function(
			label: string,
			undo: () -> boolean,
			redo: () -> boolean,
			valid: ((boolean) -> boolean)?
		): () -> boolean
			discover(undoHead())
			local step: Step = { label = label, undo = undo, redo = redo, valid = valid }
			record(step)

			return function()
				return run(false, step)
			end
		end,

		undo = function()
			return run(false)
		end,

		redo = function()
			return run(true)
		end,

		snapshot = function()
			return {
				undoCount = #past,
				redoCount = #future,
				undoLabel = if past[#past] then past[#past].label else nil,
			}
		end,
	}

	return instance
end

return History
