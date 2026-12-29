--!strict
-- Loads the pictures of presets.
local PanelScale = require(script.Parent.Parent.PanelScale)
local ContentProvider = game:GetService("ContentProvider")
local Context = require(script.Parent.Context)

local PicturePass = {}

-- Prepares the built-in picture before the menu opens.
function PicturePass.createPreload(menu: Context.Context)
	local widget = menu.widget
	local scope = menu.scope
	local anchor = menu.anchor
	local config = menu.config
	local host = menu.host

	local function cancelClassicPreload()
		if menu.classicPreload then
			pcall(task.cancel, menu.classicPreload)
			menu.classicPreload = nil
		end
	end

	local function mountClassicImage(): ImageLabel
		local image = Instance.new("ImageLabel")
		image.Name, image.Size, image.ZIndex = "ClassicWarmImage", UDim2.fromOffset(2, 2), -1
		image.BackgroundTransparency, image.BorderSizePixel, image.Interactable = 1, 0, false
		image:SetAttribute("PFXFixedPalette", true)
		image:SetAttribute("PFXUserColor", true)
		image:SetAttribute("PFXPressPassThrough", true)
		image:SetAttribute("PFXWheelPassThrough", true)

		-- All panel layouts cover the viewport origin with an opaque surface.
		image.Parent = host.Parent or host
		scope:own(image)
		return image
	end

	local function primeClassic()
		if anchor or config.picturePort or scope.destroyed or not widget.Enabled then
			return
		end

		local uri = menu.model:picture("classic")
		local image = menu.classicWarmImage or mountClassicImage()
		menu.classicWarmImage = image

		local changed = image.Image ~= uri
		if changed then
			cancelClassicPreload()
			image.Image = uri
		end

		if uri ~= "" and (changed or not image.IsLoaded) and not menu.classicPreload then
			menu.classicPreload = task.defer(function()
				pcall(ContentProvider.PreloadAsync, ContentProvider, { image })

				if menu.classicPreload == coroutine.running() then
					menu.classicPreload = nil
				end
			end)
		end
	end
	menu.primeClassic = primeClassic

	if not anchor and not config.picturePort then
		scope:addCleanup(cancelClassicPreload)
		scope:track(widget:GetPropertyChangedSignal("Enabled"):Connect(function()
			if widget.Enabled then
				primeClassic()
			else
				cancelClassicPreload()
			end
		end))
	end
end

-- Requests pictures for the visible rows.
function PicturePass.create(menu: Context.Context)
	local widget = menu.widget
	local model = menu.model
	local frame = menu.frame
	local editorMissing = menu.editorMissing
	local editorPicture = menu.editorPicture
	local list = menu.list
	local presetRows = menu.presetRows
	local pictures = menu.pictures

	local function showId(id: string)
		for index, item in menu.shown do
			if item.id == id then
				local y, height = (index - 1) * 24, PanelScale.logicalSize(list).Y
				local scroll = PanelScale.canvasPosition(list).Y
				PanelScale.setCanvasPosition(
					list,
					Vector2.new(
						0,
						if y < scroll
							then y
							else if y + 24 > scroll + height
								then math.max(0, y + 24 - height)
								else scroll
					)
				)

				return
			end
		end
	end
	menu.showId = showId

	local function updatePictures()
		menu.picturePass = false

		if menu.opened and menu.presentation == "Ring" then
			menu.refreshRingPictures()
			return
		end

		if not menu.opened or not menu.layout or menu.layout.suspended or not widget.Enabled then
			pictures:clear()
			return
		end

		local low = math.max(PanelScale.logicalPosition(list, frame).Y - 24, 0)
		local high = math.min(
			PanelScale.logicalPosition(list, frame).Y + PanelScale.logicalSize(list).Y + 24,
			0 + PanelScale.logicalSize(frame).Y
		)

		for id, row in presetRows do
			if id == "classic" then
				continue
			end

			local y = PanelScale.logicalPosition(row.button, frame).Y
			if row.button.Visible and high > low and y + 24 > low and y < high then
				local uri, tint = model:picture(id)
				local ownEpoch, wire = menu.epoch, row.item.wire
				pictures:set(row.picture, id, uri, tint, ownEpoch, function()
					return menu.opened
						and not menu.destroyed
						and widget.Enabled
						and menu.epoch == ownEpoch
						and presetRows[id] == row
						and row.item.wire == wire
						and row.button.Visible
						and PanelScale.logicalPosition(row.button, frame).Y + 24 > math.max(
							PanelScale.logicalPosition(list, frame).Y - 24,
							0
						)
						and PanelScale.logicalPosition(row.button, frame).Y
							< math.min(
								PanelScale.logicalPosition(list, frame).Y
									+ PanelScale.logicalSize(list).Y
									+ 24,
								0 + PanelScale.logicalSize(frame).Y
							)
				end)
			else
				pictures:remove(row.picture)
			end
		end

		-- Snapshot name-row preview uses the captured native values, never a new target.
		local draft = model.draft
		if draft and draft.data and editorMissing.Visible then
			local Codec = require(script.Parent.Parent.Parent.studio.ValueCodec)

			local uri = Codec.decode(draft.data.properties.Texture)
			local color = Codec.decode(draft.data.properties.Color)
			local ownEpoch = menu.epoch
			pictures:set(editorPicture, "draft", uri, color.Keypoints[1].Value, ownEpoch, function()
				return menu.opened
					and not menu.destroyed
					and model.draft == draft
					and menu.epoch == ownEpoch
					and editorMissing.Visible
			end)
		else
			pictures:remove(editorPicture)
		end
	end
	menu.updatePictures = updatePictures

	local function requestPictures()
		if menu.picturePass or menu.destroyed or not menu.opened then
			return
		end

		menu.picturePass = true
		task.defer(function()
			if not menu.destroyed then
				updatePictures()
			end
		end)
	end
	menu.requestPictures = requestPictures
end

return PicturePass
