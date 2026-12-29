--!strict
-- Shows one color channel of the picture.
local Import = require(script.Parent.Parent.Parent.studio.TextureImport)
local Channels = require(script.Parent.Parent.TextureChannels)
local ChannelBar = require(script.Parent.Parent.TextureChannelBar)
local Context = require(script.Parent.Context)

local ColorChannels = {}

-- Creates the channel buttons.
function ColorChannels.create(editor: Context.Context)
	local scope = editor.scope
	local imports = editor.imports
	local imageReady = editor.imageReady
	local topControls = editor.topControls
	local preview = editor.preview

	local function showChannelStatus(text: string)
		if
			editor.showingImage()
			and editor.drawable
			and imageReady()
			and editor.idNote == ""
			and not editor.permissionCard.Visible
		then
			local state = imports.state()
			if not state.busy then
				editor.status.Text = if text ~= "" then text else state.status
			end
		end
	end
	editor.showChannelStatus = showChannelStatus

	local channels = Channels.new(editor.image, preview.sheet, function()
		if not editor.sourceContent or scope.destroyed or not editor.ownsSource() then
			return nil, nil, false
		end

		if editor.imageEntry then
			local entry = imports.state().current
			if not entry or Import.content(entry) ~= editor.sourceContent then
				return nil, nil, false
			end
		end

		return editor.textureKey, editor.sourceContent, imageReady()
	end, function(text, mask)
		editor.channelBar.paint(mask)
		showChannelStatus(text)
	end, editor.channelPorts)
	editor.channels = channels

	editor.channelBar =
		ChannelBar.new(editor.root, editor.title, scope, editor.input, editor.hint, editor.actions, channels)
	scope:track(editor.page:GetPropertyChangedSignal("CanvasPosition"):Connect(editor.channelBar.close))

	local function deactivateChannels()
		editor.channelBar.source(nil)
		channels.invalidate()
	end
	editor.deactivateChannels = deactivateChannels

	for _, control in { editor.background, editor.edges, preview.layout, preview.play } do
		table.insert(topControls, control)
	end

	table.insert(topControls, preview.caption)
	editor.bounds.watch(preview.window)
end

return ColorChannels
