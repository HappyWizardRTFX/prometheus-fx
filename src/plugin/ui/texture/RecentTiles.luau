--!strict
-- The tiles of recently used textures.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Parent.Gui)
local Scope = require(script.Parent.Parent.Scope)
local Platform = require(script.Parent.Parent.Parent.studio.TexturePlatform)
local TextureDrop = require(script.Parent.Parent.TextureDrop)
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)
local Help = require(script.Parent.Parent.HelpContent)
local Context = require(script.Parent.Context)

local RecentTiles = {}

-- Clicks on a tile and the check for missing textures.
function RecentTiles.create(editor: Context.Context)
	local scope = editor.scope
	local input = editor.input
	local recentHistory = editor.recentHistory
	local flipbookOptions = editor.flipbookOptions
	local container = editor.container
	local imports = editor.imports
	local clearRecentPreview = editor.clearRecentPreview

	local function useRecent(id: Context.TextureRef): boolean
		return editor.applyId(id, nil, nil, nil, true)
	end
	editor.useRecent = useRecent

	local function previewRecent(id: Context.TextureRef): boolean
		if scope.destroyed or editor.owner.closed or not table.find(editor.recentList, id) then
			return false
		end

		editor.idNote = ""

		if editor.previewRecentId == id then
			clearRecentPreview()
		elseif id == TextureId.current(editor.contextTarget) then
			clearRecentPreview()
			imports.deselect()
		else
			imports.deselect()
			editor.previewRecentId = id

			editor.recentPreviewFlipbook = (if flipbookOptions then flipbookOptions.memory.read(id) else nil)
				or { layout = Enum.ParticleFlipbookLayout.None }
		end

		editor.rebuildRecent()
		editor.repaint()
		return true
	end
	editor.previewRecent = previewRecent

	local function recentClick(event: InputObject, tile: TextButton, id: Context.TextureRef): boolean
		if not container.Visible or input.active or input:isBlocked(event, tile) then
			return false
		end

		if recentHistory and editor.recent and input:matches("removeRecent", event, "click", tile) then
			if not input:claimPress(event) then
				return false
			end

			input:blockPress(event)
			local oldIndex = table.find(editor.recentList, id)
			if not oldIndex then
				return false
			end

			local history = recentHistory
			local originalIndex = oldIndex
			local function replay(removed: boolean): (boolean, string?)
				local edited = false
				local hadPreview = editor.previewRecentId == id

				local confirmed = editor.editRecent(function(list)
					local already = table.find(list, id)
					if not removed and not already then
						edited = true
						table.insert(list, math.min(originalIndex, #list + 1), id)

						if #list > TextureId.recentLimit then
							table.remove(list)
						end
					elseif removed and already then
						edited = true
						table.remove(list, already)
					end

					return list
				end)

				if not confirmed then
					return false, "Could not update Recent."
				end

				editor.rebuildRecent()

				if hadPreview and editor.previewRecentId ~= id then
					editor.repaint()
				end

				if edited and container.Visible then
					history.notice(
						if removed then "Removed from Recent · Ctrl+Z" else "Restored to Recent",
						true
					)
				end

				return true, nil
			end

			local removed, failure = history.record("PFX: Remove from Recent", replay)
			if not removed and failure then
				history.notice(failure, false)
			end

			return removed
		elseif input:matches("previewRecent", event, "click", tile) then
			if not input:claimPress(event) then
				return false
			end

			input:blockPress(event)
			return previewRecent(id)
		end

		return false
	end
	editor.recentClick = recentClick

	editor.previousRecent = ""
	local checks: { Context.RecentTile } = {}
	editor.checks = checks
	local checking = false
	local function checkTiles()
		if checking then
			return
		end

		checking = true
		task.defer(function()
			while not scope.destroyed and #checks > 0 do
				local item = table.remove(checks, 1)
				if not item then
					break
				end

				local kind = if type(item.id) == "number" then Platform.classify(item.id) else nil
				if
					not scope.destroyed
					and item.tile.Parent == editor.recentRow
					and kind
					and kind ~= Enum.AssetType.Image.Value
				then
					item.picture.Visible, item.marker.Visible = false, true
					item.tile:SetAttribute(
						"Hint",
						TextureId.uri(item.id)
							.. (if kind == Enum.AssetType.Decal.Value
								then " · Decal ID — use Copy Texture ID · "
								else " · not an image (" .. Platform.assetTypeName(kind) .. ") · ")
							.. Help.combo("removeRecent", input.mouseSettings)
							.. ": remove"
					)
				end
			end

			checking = false
		end)
	end
	editor.checkTiles = checkTiles
end

-- Creates the tiles and accepts dropped textures.
function RecentTiles.createRebuild(editor: Context.Context)
	local scope = editor.scope
	local input = editor.input
	local hint = editor.hint
	local recentRow = editor.recentRow
	local checks = editor.checks

	editor.rebuildRecent = function()
		if scope.destroyed or editor.owner.closed then
			return
		end

		local current = TextureId.current(editor.contextTarget)
		local removeCombo = Help.combo("removeRecent", input.mouseSettings)
		local previewCombo = Help.combo("previewRecent", input.mouseSettings)
		local signature = tostring(current)
			.. ":"
			.. tostring(editor.previewRecentId)
			.. ":"
			.. removeCombo
			.. ":"
			.. previewCombo
			.. ":"
			.. table.concat(editor.recentList, ",")

		if signature == editor.previousRecent then
			return
		end

		editor.previousRecent = signature
		table.clear(checks)
		editor.recentScope:destroy()
		editor.recentScope = Scope.new()

		for _, child in recentRow:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end

		for index, id in editor.recentList do
			local tile = Gui.button(recentRow, "", {
				Name = "Recent_" .. TextureId.storageKey(id),
				Position = UDim2.fromOffset(56 + (index - 1) * 30, 0),
				Size = UDim2.fromOffset(26, 26),
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				ClipsDescendants = false,
			})
			local corner = tile:FindFirstChildOfClass("UICorner")

			if corner then
				corner:Destroy()
			end

			if type(id) == "number" then
				Registry.tag(tile, "Texture.Asset:" .. TextureId.storageKey(id))
			end

			local active = id == current
			local previewed = id == editor.previewRecentId
			local picture = Instance.new("ImageLabel")
			picture.BackgroundTransparency, picture.ScaleType = 1, Enum.ScaleType.Fit
			picture.Name = "Picture"
			picture.Position, picture.Size = UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1)
			picture.Interactable = false
			picture.Image, picture.Parent = TextureId.uri(id), tile
			picture.ImageTransparency = if active or previewed then 0 else 0.3

			if active then
				local bar = Gui.frame(tile, {
					Name = "SelectedBar",
					Position = UDim2.fromOffset(0, 28),
					Size = UDim2.fromOffset(26, 3),
					BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
					Interactable = false,
				})

				local radius = Instance.new("UICorner")
				radius.CornerRadius = UDim.new(0.5, 0)
				radius.Parent = bar
			end

			if previewed then
				Gui.corner(picture, 3)

				local frame = Gui.frame(tile, {
					Name = "PreviewOutline",
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
					Interactable = false,
					ZIndex = picture.ZIndex + 2,
				})
				Gui.corner(frame, 3)

				local outline = Gui.stroke(frame, Gui.tint("selectedStroke", Gui.colors.accent), 2)
				outline.Name = "PreviewStroke"
				outline.BorderStrokePosition = Enum.BorderStrokePosition.Inner
				outline.Transparency = 0
			end

			if not active and not previewed then
				editor.recentScope:track(tile.MouseEnter:Connect(function()
					picture.ImageTransparency = 0
				end))

				editor.recentScope:track(tile.MouseLeave:Connect(function()
					picture.ImageTransparency = 0.3
				end))
			end

			local marker = Gui.label(tile, {
				Name = "UnknownTexture",
				Text = "?",
				Size = UDim2.fromScale(1, 1),
				TextSize = 12,
				TextColor3 = Gui.colors.dim,
				TextXAlignment = Enum.TextXAlignment.Center,
				Visible = false,
			})
			table.insert(checks, { id = id, tile = tile, picture = picture, marker = marker })

			if hint then
				local previewTip = if previewCombo ~= "" and previewCombo ~= "Off"
					then " · " .. previewCombo .. (if previewed then ": stop preview" else ": preview only")
					else ""

				hint(
					tile,
					TextureId.uri(id)
						.. " · Click: use on emitter"
						.. previewTip
						.. " · "
						.. removeCombo
						.. ": remove from Recent"
				)
			end

			editor.recentScope:track(tile.InputBegan:Connect(function(event)
				editor.recentClick(event, tile, id)
			end))

			editor.recentScope:track(tile.Activated:Connect(function(event)
				if not input:isBlocked(event, tile) then
					editor.useRecent(id)
				end
			end))
		end

		editor.checkTiles()
		local shown = #editor.recentList > 0
		if recentRow.Visible ~= shown then
			recentRow.Visible = shown
			editor.layoutPreview()
		end
	end

	editor.drop = TextureDrop.new(editor.container, scope, input, editor.applyId, function()
		return editor.contextTarget ~= nil and editor.contextTarget:IsDescendantOf(game)
	end)
end

return RecentTiles
