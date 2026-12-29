--!strict
-- Flipbook settings of a texture before it is written to the emitter.
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Context = require(script.Parent.Context)

local FlipbookState = {}

-- Reads and remembers the flipbook settings.
function FlipbookState.create(editor: Context.Context)
	local flipbookOptions = editor.flipbookOptions

	editor.localFlipbook = nil

	local function syncGrid(): boolean
		return not flipbookOptions or flipbookOptions.sync()
	end
	editor.syncGrid = syncGrid

	local function previewPatch(emitter: Flipbook.Source?): Flipbook.Patch?
		local current = editor.localFlipbook
		if
			emitter
			and current
			and current.emitter == emitter
			and current.texture == emitter.TextureContent
		then
			return current.patch
		end

		return nil
	end
	editor.previewPatch = previewPatch

	local function setPreviewPatch(emitter: Flipbook.Source?, patch: Flipbook.Patch?)
		editor.localFlipbook = if emitter and patch
			then { emitter = emitter, texture = emitter.TextureContent, patch = patch }
			else nil
	end
	editor.setPreviewPatch = setPreviewPatch

	local function rememberGrid(id: Context.TextureRef?, emitter: Flipbook.Source?, patch: Flipbook.Patch?)
		if not id or not flipbookOptions or not patch or patch.layout == nil then
			return
		end

		local state = Flipbook.read(emitter, patch)
		flipbookOptions.memory.write(id, state)
	end
	editor.rememberGrid = rememberGrid
end

return FlipbookState
