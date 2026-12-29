--!strict
-- Draws the curves and their pictures.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local FavoriteCodec = require(script.Parent.Parent.Parent.editor.QuickFavoriteCodec)
local PanelScale = require(script.Parent.Parent.PanelScale)
local Presets = require(script.Parent.Parent.Parent.editor.Presets)
local CurvePreset = require(script.Parent.Parent.Parent.editor.CurvePreset)
local Scope = require(script.Parent.Parent.Scope)
local Action = require(script.Parent.Parent.ActionLease)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Context = require(script.Parent.Context)

local Drawing = {}

-- Creates refreshImages.
function Drawing.create(library: Context.Context)
	local view = library.view
	local list = library.list
	local thumbnail = library.thumbnail

	local function clearImages()
		library.thumbnailsAgain = false

		if library.thumbnailTask then
			pcall(task.cancel, library.thumbnailTask)
			library.thumbnailTask = nil
		end

		for _, button in view.templates do
			if library.model.records[button:GetAttribute("PresetId") :: string] then
				for _, name in { "CurveThumbnail", "PresetCustomIcon" } do
					local icon = button:FindFirstChild(name)
					if icon then
						icon:Destroy()
					end
				end
			end
		end

		thumbnail.retain({})
	end
	library.clearImages = clearImages

	local function visible(): boolean
		if
			library.closed
			or library.scope.destroyed
			or not library.input.widget.Enabled
			or PanelScale.logicalSize(list).X <= 0
			or PanelScale.logicalSize(list).Y <= 0
		then
			return false
		end

		local ancestor: Instance? = list
		while ancestor do
			if ancestor:IsA("GuiObject") and not ancestor.Visible then
				return false
			end

			ancestor = ancestor.Parent
		end

		return true
	end

	library.refreshImages = function()
		if not visible() then
			clearImages()
			return
		end

		-- Keep approved artwork present while the curve-specific image loads.
		-- Editing availability (e.g. Settings) does not hide a visible library.
		for _, button in view.templates do
			local y = button.Position.Y.Offset - PanelScale.canvasPosition(list).Y
			if
				library.model.records[button:GetAttribute("PresetId") :: string]
				and y >= -28
				and y <= PanelScale.logicalSize(list).Y + 28
				and not button:FindFirstChild("CurveThumbnail")
				and not button:FindFirstChild("PresetCustomIcon")
			then
				Icons.scale(Icons.mount(button, "PresetCustom", Gui.colors.muted, 22), 0.9)
			end
		end

		if library.thumbnailTask then
			library.thumbnailsAgain = true
			return
		end

		library.thumbnailsAgain = false
		local token = library.generation
		library.thumbnailTask = task.defer(function()
			for _, button in view.templates do
				if library.closed or token ~= library.generation or not visible() then
					break
				end

				local id = button:GetAttribute("PresetId") :: string
				local record = library.model.records[id]
				local y = button.Position.Y.Offset - PanelScale.canvasPosition(list).Y
				if
					record
					and y >= -28
					and y <= PanelScale.logicalSize(list).Y + 28
					and not button:FindFirstChild("CurveThumbnail")
				then
					local dataKey = CurvePreset.canonical(record.data)
					local function valid(): boolean
						return not library.closed
							and button.Parent == list
							and visible()
							and token == library.generation
							and button:GetAttribute("CurveDataKey") == dataKey
					end

					local image = thumbnail.mount(button, record.data, Gui.colors.muted, valid)
					if image then
						Icons.scale(image, 0.9)
						local fallback = button:FindFirstChild("PresetCustomIcon")
						if fallback then
							fallback:Destroy()
						end
					end

					game:GetService("RunService").Heartbeat:Wait()
				end
			end

			library.thumbnailTask = nil

			if library.thumbnailsAgain then
				library.thumbnailsAgain = false
				library.refreshImages()
			end
		end)
	end
end

-- Creates rebuild.
function Drawing.createRebuild(library: Context.Context)
	local view = library.view
	local input = library.input
	local ports = library.ports
	local actions = library.actions
	local bound = library.bound
	local buttonActions = library.buttonActions

	library.rebuild = function()
		library.generation += 1
		library.closeMenu()

		if library.drag then
			input:finish(true)
		end

		if library.thumbnailTask then
			pcall(task.cancel, library.thumbnailTask)
			library.thumbnailTask = nil
		end

		local entries: { Presets.Entry } = {}
		local retained: { [string]: boolean } = {}

		for _, id in library.model.order do
			local builtin, record = Presets.describe(id), library.model.records[id]
			if builtin then
				table.insert(entries, builtin)
			elseif record then
				table.insert(entries, { id = id, name = record.name })
				retained[CurvePreset.canonical(record.data)] = true
			end
		end

		view.syncTemplates(entries)
		library.shownWire = library.wire
		library.thumbnail.retain(retained)
		table.clear(actions)

		for _, button in view.templates do
			local id = button:GetAttribute("PresetId") :: string
			local record = library.model.records[id]
			if record then
				local dataKey = CurvePreset.canonical(record.data)
				if button:GetAttribute("CurveDataKey") ~= dataKey then
					local old = button:FindFirstChild("CurveThumbnail")
						or button:FindFirstChild("PresetCustomIcon")
					if old then
						old:Destroy()
					end

					button:SetAttribute("CurveDataKey", dataKey)
				end
			end

			Registry.tag(button, FavoriteCodec.curveId(id))

			if not bound[button] then
				bound[button] = true
				local owner: Scope.Scope = view.templateScopes[button]
				require(script.Parent.Parent.ButtonFeedback).attach(button, owner).presetHover()

				owner:addCleanup(function()
					bound[button] = nil
					buttonActions[button] = nil
				end)

				actions[id] = Action.bind(button, owner, input, ports.context, function()
					return library.generation + library.menuGeneration + ports.generation()
				end, function()
					return ports.available()
						and not library.shield.Visible
						and not (input.active and input.state ~= "Wheel")
						and ports.settle()
				end, function()
					return ports.apply(id, false)
				end, function()
					return ports.apply(id, true)
				end, function(event)
					input:captureModifiers(event)
					return true
				end, "mirrorPreset")

				button:SetAttribute("CurveRowBound", true)
				owner:track(button.InputBegan:Connect(function(event)
					library.press(button, event)
				end))

				owner:addCleanup(function()
					actions[id] = nil
				end)
			else
				-- Existing action leases read the live row generation; no reconnect on reorder.
				local existing = button:GetAttribute("PresetId") :: string
				actions[existing] = buttonActions[button]
			end

			buttonActions[button] = actions[id]
		end

		library.refreshImages()
	end
end

return Drawing
