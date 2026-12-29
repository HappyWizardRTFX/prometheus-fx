--!strict
-- The list of recently used textures.
local Scope = require(script.Parent.Parent.Scope)
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Context = require(script.Parent.Context)

local Recent = {}

-- The state of the list and the way to change it.
function Recent.create(editor: Context.Context)
	local recent = editor.recent
	local captureSelection = editor.captureSelection
	local groupTargets = editor.groupTargets

	-- The ID field and Recent write the emitter's Texture (one Undo each).
	editor.recentList = {}
	editor.recentRevision = 0
	editor.recentLoad = nil
	editor.previewRecentId = nil
	editor.recentPreviewFlipbook = nil
	local function clearRecentPreview()
		editor.previewRecentId = nil
		editor.recentPreviewFlipbook = nil
	end
	editor.clearRecentPreview = clearRecentPreview

	editor.idNote = ""
	editor.layoutPreview = function() end
	editor.recentScope = Scope.new()

	local function emitterUri(): string
		local id = TextureId.current(editor.contextTarget)
		return if id then TextureId.uri(id) else TextureId.address(editor.contextTarget)
	end
	editor.emitterUri = emitterUri

	editor.rebuildRecent = function() end
	editor.idRequest = 0
	editor.pendingLookup = nil

	local function captureContext(): Context.TargetContext
		local target = editor.contextTarget
		local selectionIsCurrent = if captureSelection then captureSelection() else nil
		local members, allowed

		if groupTargets then
			members, allowed = groupTargets()
		end

		return {
			target = target,
			selectionIsCurrent = selectionIsCurrent,
			members = members,
			allowed = allowed,
		}
	end
	editor.captureContext = captureContext

	local function contextIsCurrent(context: Context.TargetContext): boolean
		return not editor.scope.destroyed
			and context.target ~= nil
			and context.target == editor.contextTarget
			and editor.container.Visible
			and editor.input.widget.Enabled
			and (not context.selectionIsCurrent or context.selectionIsCurrent())
	end
	editor.contextIsCurrent = contextIsCurrent

	local function editRecent(change: TextureId.RecentEdit): boolean
		local values = if recent then recent.edit(change) else change(table.clone(editor.recentList))
		if not values then
			return false
		end

		editor.recentRevision += 1
		editor.recentList = values
		if editor.previewRecentId ~= nil and not table.find(editor.recentList, editor.previewRecentId) then
			clearRecentPreview()
		end

		return true
	end
	editor.editRecent = editRecent
end

-- Loads the saved list.
function Recent.load(editor: Context.Context)
	local scope = editor.scope
	local recent = editor.recent
	local owner = editor.owner
	local clearRecentPreview = editor.clearRecentPreview

	local function cancelRecentLoad()
		local worker = editor.recentLoad
		editor.recentLoad = nil

		if worker and worker ~= coroutine.running() then
			pcall(task.cancel, worker)
		end
	end
	editor.cancelRecentLoad = cancelRecentLoad

	local function readRecent()
		if not recent or owner.closed or scope.destroyed then
			return
		end

		cancelRecentLoad()
		local revision, placeId = editor.recentRevision, game.PlaceId
		local ids, available, provisional = recent.read(true)

		if
			scope.destroyed
			or owner.closed
			or editor.recentRevision ~= revision
			or game.PlaceId ~= placeId
		then
			return
		end

		if available ~= false or provisional then
			editor.recentList = ids
			local droppedPreview = editor.previewRecentId ~= nil
				and not table.find(editor.recentList, editor.previewRecentId)
			if droppedPreview then
				clearRecentPreview()
			end

			editor.rebuildRecent()

			if droppedPreview then
				editor.repaint()
			end
		end

		if available ~= false then
			return
		end

		editor.recentLoad = task.defer(function()
			local loaded, ready = recent.read()

			if editor.recentLoad ~= coroutine.running() then
				return
			end

			editor.recentLoad = nil

			if
				ready ~= false
				and not scope.destroyed
				and not owner.closed
				and editor.recentRevision == revision
				and game.PlaceId == placeId
			then
				editor.recentList = loaded
				local droppedPreview = editor.previewRecentId ~= nil
					and not table.find(editor.recentList, editor.previewRecentId)
				if droppedPreview then
					clearRecentPreview()
				end

				editor.rebuildRecent()

				if droppedPreview then
					editor.repaint()
				end
			end
		end)
	end
	editor.readRecent = readRecent

	if recent then
		scope:track(game:GetPropertyChangedSignal("PlaceId"):Connect(function()
			editor.recentRevision += 1
			editor.recentList = {}
			local droppedPreview = editor.previewRecentId ~= nil

			clearRecentPreview()
			editor.rebuildRecent()

			if droppedPreview then
				editor.repaint()
			end

			readRecent()
		end))
	end

	readRecent()
end

-- Adds a texture to the list when the emitter gets it.
function Recent.observe(editor: Context.Context)
	local imports = editor.imports
	local owner = editor.owner

	-- Identity, not the Name: two emitters can share a name.
	editor.recentTarget = nil
	editor.recentId = nil
	local observer: RBXScriptConnection? = nil
	local function observe(target: Flipbook.Source?)
		if editor.observedTarget == target then
			return
		end

		if observer then
			observer:Disconnect()
		end

		editor.observedTarget = target
		editor.observedContent = if target then target.TextureContent else nil
		local repaintQueued = false
		observer = if target
			then target.Changed:Connect(function(name)
				if
					repaintQueued
					or (
						not Flipbook.managed[name]
						and name ~= "FlipbookMode"
						and name ~= "Texture"
						and name ~= "TextureContent"
					)
				then
					return
				end

				repaintQueued = true
				task.defer(function()
					repaintQueued = false

					if not owner.closed and editor.observedTarget == target then
						local content = target.TextureContent
						if content ~= editor.observedContent then
							editor.observedContent = content
							editor.clearRecentPreview()

							if imports.preview.texture(target) == nil then
								imports.deselect()
							end
						end
					end

					if not owner.closed and editor.observedTarget == target and editor.root.Visible then
						editor.repaint()
					end
				end)
			end)
			else nil
	end
	editor.observe = observe
end

return Recent
