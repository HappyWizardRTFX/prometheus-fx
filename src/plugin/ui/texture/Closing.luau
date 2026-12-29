--!strict
-- Stops everything when the page closes.

local Context = require(script.Parent.Context)

local Closing = {}

-- Creates close.
function Closing.create(editor: Context.Context)
	local scope = editor.scope
	local input = editor.input
	local owner = editor.owner

	local function close()
		if owner.closed then
			return
		end

		if input.activeSurface == editor.canvas then
			input:finish(true)
		end

		owner.closed = true
		editor.channels.close()
		editor.clearImageNotifications()
		editor.observe(nil)

		if editor.flipbook then
			editor.flipbook.deactivate()
		end

		editor.cancelRecentLoad()
		editor.dimensions.close()

		pcall(function()
			editor.image.Image = ""
		end)

		editor.sourceContent, editor.imageObject, editor.imageTarget, editor.contextTarget =
			nil, nil, nil, nil
		editor.edit, editor.recentTarget = nil, nil
		editor.clearRecentPreview()
		editor.sourceKnown, editor.intrinsic, editor.textureKey, editor.identity = nil, nil, nil, ""
		editor.imageEntry, editor.imageRecent, editor.imageSource = nil, nil, ""
		editor.galleryScope:destroy()

		editor.recentScope:destroy()
		editor.imports.close()
	end
	editor.close = close

	scope:addCleanup(close)
	scope:track(editor.root.Destroying:Connect(close))
end

return Closing
