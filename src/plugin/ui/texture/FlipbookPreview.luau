--!strict
-- Plays the flipbook over the picture.
local Geometry = require(script.Parent.Parent.TextureGeometry)
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local FlipbookView = require(script.Parent.Parent.FlipbookView)
local Context = require(script.Parent.Context)

local FlipbookPreview = {}

-- Creates the flipbook preview.
function FlipbookPreview.create(editor: Context.Context)
	local scope = editor.scope
	local input = editor.input
	local flipbookOptions = editor.flipbookOptions
	local container = editor.container
	local imports = editor.imports
	local syncGrid = editor.syncGrid
	local editFlipbook = editor.editFlipbook

	local function quickSource(): (Context.QuickTarget?, Flipbook.State?, string?)
		local disk = if container.Visible then imports.state().current else nil
		if disk and ((disk.uri and disk.uri ~= "") or disk.image) then
			return nil, Flipbook.read(Flipbook.source(editor.contextTarget), disk.flipbook), nil
		end

		if container.Visible and editor.previewRecentId ~= nil then
			return nil,
				Flipbook.read(Flipbook.source(editor.contextTarget), editor.recentPreviewFlipbook),
				nil
		end

		local target = if flipbookOptions and flipbookOptions.quickTarget
			then flipbookOptions.quickTarget()
			else nil
		local emitter = if target then Flipbook.source(target.target) else nil
		if not emitter then
			return nil, nil, "Select a particle emitter."
		end

		if emitter.TextureContent == Content.none then
			return nil, nil, "Assign a texture first."
		end

		return target, Flipbook.read(emitter, editor.previewPatch(emitter)), nil
	end

	local function captureQuick(): (Flipbook.State?, ((Flipbook.Patch) -> (boolean, string?))?)
		local target, state = quickSource()
		if not state then
			return nil, nil
		end

		local disk = if target then nil else imports.state().current
		local recentPreview = if target or disk then nil else editor.previewRecentId
		local emitter = Flipbook.source(if target then target.target else nil)
		local content = if emitter then emitter.TextureContent else nil
		local sync = syncGrid()
		local function apply(patch: Flipbook.Patch): (boolean, string?)
			local nextTarget, latest = quickSource()
			local changed = "The flipbook changed. Reopen this favorite."

			if
				scope.destroyed
				or not input.widget.Enabled
				or not latest
				or syncGrid() ~= sync
				or (target and (not nextTarget or nextTarget.target ~= target.target or not target.current()))
				or (emitter and emitter.TextureContent ~= content)
				or (disk and (not container.Visible or imports.state().current ~= disk))
				or (
					recentPreview ~= nil
					and (not container.Visible or editor.previewRecentId ~= recentPreview)
				)
			then
				return false, changed
			end

			for _, field in Flipbook.fields do
				if (state :: any)[field] ~= (latest :: any)[field] then
					return false, changed
				end
			end

			local ok = editFlipbook(patch, target)
			return ok, if ok then nil else editor.idNote
		end

		return state, apply
	end

	local preview = FlipbookView.new(editor.canvas, scope, input, {
		ghost = editor.ghost,
		hint = editor.hint,
		apply = editFlipbook,
		record = if flipbookOptions then flipbookOptions.record else nil,
		smallParent = container,
		quick = if flipbookOptions
				and flipbookOptions.quickTarget
				and flipbookOptions.quickOpen
			then {
				poll = function(command)
					local _, state, reason = quickSource()
					if not state then
						return false, reason
					end

					local x, y = Flipbook.grid(state)
					if command == "Play" and x * y <= 1 then
						return false, "Choose a layout with more than one frame."
					end

					return true, nil
				end,

				open = function()
					local target, state = quickSource()
					local quickOpen = flipbookOptions.quickOpen
					return state ~= nil
						and quickOpen ~= nil
						and quickOpen(if target then target.target else nil)
				end,

				apply = function(patch)
					local target, state = quickSource()
					return state ~= nil and editFlipbook(patch, target)
				end,

				current = function()
					local _, state = quickSource()
					return if state then state.FlipbookLayout.Name else nil
				end,

				capture = captureQuick,
			}
			else nil,
		notice = function(message)
			editor.idNote = message
			editor.repaint()
		end,

		place = function()
			editor.place(true)
		end,

		source = function()
			return if editor.ownsSource() then editor.sourceContent else nil,
				Geometry.validSize(editor.intrinsic) or editor.imageReady()
		end,
	})
	editor.preview = preview

	editor.flipbook = preview
end

return FlipbookPreview
