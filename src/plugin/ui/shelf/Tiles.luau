--!strict
-- One tile for every gradient.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Scope = require(script.Parent.Parent.Scope)
local Swatch = require(script.Parent.Parent.GradientSwatch)
local Builtins = require(script.Parent.Parent.Parent.editor.ColorPresets)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Hatch = require(script.Parent.Parent.HiddenGradientHatch)
local Context = require(script.Parent.Context)

local Tiles = {}

-- Creates one tile.
function Tiles.create(shelf: Context.Context)
	local list = shelf.list
	local pulse = shelf.pulse

	local function tile(name: string, points: { Types.ColorPoint }): TextButton
		local button = Gui.button(list, "", {
			Name = name,
			ClipsDescendants = true,
			BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		})

		local preview = Gui.frame(button, {
			Name = "Preview",
			ClipsDescendants = true,
			Position = UDim2.fromOffset(3, 3),
			Size = UDim2.new(1, -6, 1, -6),
			BackgroundTransparency = 1,
			Interactable = false,
		})
		Swatch.draw(preview, points)

		local edge = Gui.frame(preview, {
			Name = "RoundedEdge",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Interactable = false,
			ZIndex = preview.ZIndex + 2,
		})
		Gui.corner(edge, 4)

		local outer = Gui.stroke(edge, button.BackgroundColor3, 4)
		outer.BorderStrokePosition = Enum.BorderStrokePosition.Outer
		local selection = Gui.stroke(edge, Gui.tint("selectedStroke", Gui.colors.accent), 1)
		selection.BorderStrokePosition = Enum.BorderStrokePosition.Inner
		selection.Name, selection.Enabled = "SelectedStroke", false
		require(script.Parent.Parent.ButtonFeedback).attach(button, shelf.rowScope).presetHover(preview)

		shelf.rowScope:track(button:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
			outer.Color = button.BackgroundColor3
		end))

		return button
	end
	shelf.tile = tile

	local function flashRow(id: string)
		local token = shelf.generation
		task.defer(function()
			local button = shelf.rows[id]
			if not shelf.alive() or shelf.generation ~= token or not button then
				return
			end

			local y = button.Position.Y.Offset
			PanelScale.setCanvasPosition(
				list,
				Vector2.new(
					0,
					math.clamp(
						y - (PanelScale.logicalSize(list).Y - PanelScale.logicalSize(button).Y) / 2,
						0,
						math.max(0, list.CanvasSize.Y.Offset - PanelScale.logicalSize(list).Y)
					)
				)
			)

			pulse.rebind({
				{
					id = id,
					position = PanelScale.logicalPosition(button, shelf.root)
						+ PanelScale.logicalSize(button) / 2,
					diameter = math.max(
						1,
						math.min(PanelScale.logicalSize(button).X, PanelScale.logicalSize(button).Y) / 3.5
					),
				},
			}, Tokens.colors.okText)

			pulse.start({ [id] = true }, Tokens.colors.okText)
		end)
	end
	shelf.flashRow = flashRow
end

-- Creates the tiles of the open tab.
function Tiles.createRebuild(shelf: Context.Context)
	local list = shelf.list
	local rows = shelf.rows
	local variants = shelf.variants
	local rowActions = shelf.rowActions
	local tileIds = shelf.tileIds
	local saveButton = shelf.saveButton
	local mineEmpty = shelf.mineEmpty
	local bindButton = shelf.bindButton
	local tile = shelf.tile

	shelf.rebuild = function(preserveUndo: boolean?)
		if not shelf.alive() then
			return
		end

		shelf.generation += 1

		if preserveUndo and shelf.undoOffer then
			shelf.toastGeneration = shelf.generation
		else
			shelf.dismissToast()
		end

		shelf.pulse.stop()
		shelf.cancelDrag()

		for _, button in rowActions do
			shelf.actions[button] = nil
		end

		table.clear(rowActions)
		shelf.rowScope:destroy()
		shelf.rowScope = Scope.new()

		for _, child in list:GetChildren() do
			child:Destroy()
		end

		table.clear(rows)
		table.clear(variants)
		table.clear(tileIds)
		shelf.lastSource, shelf.lastEditable = nil, nil

		local items = shelf.catalog()
		shelf.drawnSaved = {}
		local hiddenCount = 0
		local visibleCount = 0

		for _, item in items do
			if item.record then
				table.insert(shelf.drawnSaved, item.record)
			end

			local itemHidden = table.find(shelf.layoutPrefs.hidden, item.id) ~= nil
			if itemHidden then
				hiddenCount += 1

				if not shelf.revealing then
					continue
				end
			else
				visibleCount += 1
			end

			local itemId = item.id
			local button

			if not item.record then
				local index, points = item.variant, item.points
				button = tile("Variant" .. item.category .. "_" .. index, points)
				button:SetAttribute("Variant", index)
				button:SetAttribute("Category", item.category)
				table.insert(variants, button)

				bindButton(button, function()
					local ok = shelf.applyBuiltin(item.category, index)
					shelf.updateSelection()
					return ok
				end, nil, shelf.rowScope, true, true)
			else
				local record = item.record
				button = tile("Saved" .. record.id, record.points)
				rows[record.id] = button

				bindButton(button, function()
					local ok = shelf.apply(record.points)
					if ok then
						shelf.selectedId = record.id
						shelf.lastSource = nil
					end

					shelf.updateSelection()
					return ok
				end, nil, shelf.rowScope, true, true)
			end

			local title = if item.record
				then item.record.name
				else Builtins.builtins[item.category].name .. " " .. tostring(item.variant)

			shelf.registry.tag(button, "Color.Gradient:" .. itemId)

			if itemHidden then
				button.BackgroundTransparency = math.min(1, button.BackgroundTransparency + 0.45)
				for _, object in button:GetDescendants() do
					if object:IsA("ImageLabel") then
						object.ImageTransparency = math.min(1, object.ImageTransparency + 0.45)
					elseif object:IsA("GuiObject") then
						object.BackgroundTransparency = math.min(1, object.BackgroundTransparency + 0.45)
					end
				end

				Hatch.mount(button:FindFirstChild("Preview") :: Frame, shelf.rowScope)
			end

			require(script.Parent.Parent.Tooltip).gestures(button, "Shelf", title, shelf.rowScope)
			tileIds[button] = itemId
			button:SetAttribute("PresetId", itemId)

			local ownedButton = button
			shelf.rowScope:track(button.InputBegan:Connect(function(event)
				shelf.dragPress(ownedButton, event)
			end))
		end

		shelf.tabs.Visible, list.Visible, shelf.footer.Visible =
			shelf.expanded, shelf.expanded, shelf.expanded
		shelf.showHidden.Visible = shelf.expanded and hiddenCount > 0
		shelf.header.Visible = shelf.expanded and (shelf.category == "mine" or hiddenCount > 0)
		saveButton.Visible = shelf.expanded and shelf.category == "mine"
		mineEmpty.Visible = saveButton.Visible and visibleCount == 0
		mineEmpty.Text = if hiddenCount > 0
			then "All gradients here are hidden. Press + to save the current one."
			else "No saved gradients yet. Press + to save the current one."

		shelf.mineCount.Text = if shelf.category == "mine" then "Mine " .. visibleCount else ""
		shelf.hiddenCountText.Text = hiddenCount .. " hidden"
		shelf.layout()
		shelf.footerState()
		shelf.updateSelection()
	end
end

return Tiles
