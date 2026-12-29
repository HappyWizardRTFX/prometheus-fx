--!strict
-- Switches and drags tabs.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Input = require(script.Parent.Parent.InputAdapter)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local Draft = require(script.Parent.Parent.TextDraft)
local PresetLayout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Context = require(script.Parent.Context)

local Tabs = {}

-- Creates the function that opens a tab.
function Tabs.create(shelf: Context.Context)
	shelf.selectCategory = function(value: number | string): boolean
		local selectedKey = shelf.categoryKey(value)
		if not selectedKey or shelf.busy or not shelf.settleName() then
			return false
		end

		shelf.generation += 1
		shelf.revealing = false
		shelf.category = selectedKey

		if selectedKey == "mine" then
			shelf.refresh()
		end

		shelf.rebuild(true)
		shelf.styleTabs()
		return true
	end

	shelf.tabMarker = Gui.frame(shelf.tabs, {
		Name = "TabInsertion",
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		Visible = false,
		Interactable = false,
		ZIndex = 20,
	})
end

-- Handles keys and clicks outside while a tab is renamed.
function Tabs.createKeys(shelf: Context.Context)
	local input = shelf.input
	local root = shelf.root
	local dialog = shelf.dialog
	local consumedKeys = shelf.consumedKeys

	shelf.cancelTabs = function()
		if shelf.tabDrag then
			input:finish(true)
		end

		shelf.tabDrag = nil
		shelf.tabMarker.Visible = false
	end

	shelf.key = function(name: string): boolean
		if dialog.owns(root) then
			return dialog.key(name)
		end

		if name == "Escape" and shelf.tabDrag then
			shelf.cancelTabs()
			return true
		end

		if not shelf.rename then
			return false
		end

		if name == "Escape" then
			shelf.cancelName()
			return true
		end

		if name == "Return" or name == "KeypadEnter" then
			shelf.settleName()
			return true
		end

		return false
	end

	shelf.nameKey = function(event: InputObject): boolean
		if consumedKeys[event] then
			return true
		end

		if event.UserInputType ~= Enum.UserInputType.Keyboard then
			return false
		end

		if shelf.key(event.KeyCode.Name) then
			consumedKeys[event] = true
			return true
		end

		return false
	end

	local function outside(event: InputObject): boolean
		if dialog.owns(root) then
			return dialog.route(event)
		end

		if
			shelf.rename
			and Input.isPress(event.UserInputType)
			and not input:inside(shelf.rename.field)
			and not shelf.settleName()
		then
			input:blockPress(event)
			return true
		end

		return false
	end
	shelf.outside = outside
end

-- Handles a press on a tab.
function Tabs.createPress(shelf: Context.Context)
	local scope = shelf.scope
	local input = shelf.input
	local getSession = shelf.getSession
	local tabs = shelf.tabs
	local shown = shelf.shown
	local tabMarker = shelf.tabMarker
	local sameContext = shelf.sameContext

	local renameTask: thread? = nil
	local queuedTab: TextButton? = nil
	shelf.cancelRenameTask = function()
		if renameTask then
			pcall(task.cancel, renameTask)
			renameTask = nil
		end

		queuedTab = nil
	end

	local function tabRight(button: TextButton): boolean
		if
			shelf.busy
			or not shown()
			or input.active
			or input:modalBlocked(button)
			or input.blockedButton ~= nil
			or (shelf.rename and input:inside(shelf.rename.field))
			or not shelf.settleName()
		then
			return false
		end

		if queuedTab == button and renameTask then
			return true
		end

		shelf.cancelRenameTask()
		local epoch, session = shelf.generation, getSession()
		local sessionEpoch = if session then session.epoch else 0

		queuedTab = button
		renameTask = task.defer(function()
			game:GetService("RunService").Heartbeat:Wait()
			renameTask, queuedTab = nil, nil

			if
				not shown()
				or shelf.generation ~= epoch
				or session ~= getSession()
				or not button.Parent
				or (session and session.epoch ~= sessionEpoch)
			then
				return
			end

			shelf.beginTabRename(button:GetAttribute("TabKey") :: string)
		end)

		return true
	end
	shelf.tabRight = tabRight

	scope:addCleanup(shelf.cancelRenameTask)
	scope:track(input.widget.WindowFocusReleased:Connect(shelf.cancelRenameTask))

	local function tabPress(button: TextButton, event: InputObject)
		local renameGesture = input:matches("renameCategory", event, nil, button)
		local moveGesture = input:matches("moveCategory", event, "drag", button)

		if renameGesture then
			tabRight(button)
			return
		end

		if
			not moveGesture
			or shelf.busy
			or not shown()
			or input.active
			or input:isBlocked(event, button)
			or not shelf.settleName()
		then
			return
		end

		local tabKey = button:GetAttribute("TabKey") :: string

		if not shelf.settle() or not input:claimPress(event) then
			return
		end

		local s = getSession()
		if not s then
			return
		end

		local start = input:position(tabs)

		input:begin(event, tabs, function(_, delta)
			local state = shelf.tabDrag
			if not state or not sameContext(state) then
				input:finish(true)
				return
			end

			state.moved = state.moved or delta.Magnitude > 4
			local point = input:position(tabs)
			state.slot = math.clamp(
				math.floor(point.X / math.max(1, PanelScale.logicalSize(tabs).X / 6) + 0.5) + 1,
				1,
				7
			)
			tabMarker.Position = UDim2.new((state.slot - 1) / 6, -1, 0, 0)
			tabMarker.Visible = state.moved and input:inside(tabs)
		end, function(cancel)
			local state = shelf.tabDrag
			shelf.tabDrag = nil
			tabMarker.Visible = false

			if cancel or not state or not state.moved or not input:inside(tabs) or not sameContext(state) then
				return
			end

			local visible = {}

			for _, id in state.layout.categoryOrder or PresetLayout.tabs do
				if shelf.categoryKey(id) then
					table.insert(visible, id)
				end
			end

			local from = table.find(visible, state.key)
			if not from then
				return
			end

			local destination = state.slot
			if destination > from then
				destination -= 1
			end

			table.remove(visible, from)
			local onto = visible[destination]
			local after = Read.copy(state.layout)
			local index = table.find(after.categoryOrder, state.key)
			if index then
				table.remove(after.categoryOrder, index)
			end

			local targetIndex = if onto
				then table.find(after.categoryOrder, onto)
				else #after.categoryOrder + 1
			table.insert(after.categoryOrder, targetIndex or #after.categoryOrder + 1, state.key)
			shelf.saveLayout(after, state.layout, true)
		end, true)

		shelf.tabDrag = {
			key = tabKey,
			layout = Read.copy(shelf.layoutPrefs),
			owner = Draft.owner(s),
			epoch = s.epoch,
			revision = s.revision,
			generation = shelf.generation,
			start = start,
			moved = false,
			slot = 1,
		}
	end
	shelf.tabPress = tabPress
end

-- Creates the tabs and draws the shelf for the first time.
function Tabs.createButtons(shelf: Context.Context)
	local scope = shelf.scope
	local pluginInstance = shelf.pluginInstance
	local hint = shelf.hint
	local toggleButton = shelf.toggleButton
	local actions = shelf.actions
	local bindButton = shelf.bindButton
	local registry = shelf.registry

	scope:addCleanup(shelf.cancelName)
	scope:addCleanup(shelf.cancelTabs)

	local categoryHints: { [string]: string } = {
		Fire = "Fire — Warm fire, spark and explosion gradients.",
		Water = "Water — Cool water, ice and splash gradients.",
		Smoke = "Smoke — Soft smoke, dust and cloud gradients.",
		Magic = "Magic — Bright glowing spell and energy gradients.",
		Gray = "Gray — Neutral black-to-white gradients for tinting.",
		Mine = "Mine — Gradients you saved yourself.",
	}

	for i, name in { "Fire", "Water", "Smoke", "Magic", "Gray", "Mine" } do
		local index = if i == 6 then 0 else i
		local button = Gui.button(shelf.tabs, name, {
			Name = name,
			Position = UDim2.fromScale((i - 1) / 6, 0),
			Size = UDim2.new(1 / 6, -3, 1, 0),
			TextSize = 10,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		button:SetAttribute("Category", index)
		button:SetAttribute("PFXLongHintDelay", true)

		require(script.Parent.Parent.ButtonFeedback).attach(button, scope).presetHover()
		button:SetAttribute("TabKey", PresetLayout.tabs[i])
		local stroke = Gui.stroke(button, Gui.tint("accent", Gui.colors.accent, nil, true))
		stroke.Name, stroke.Enabled = "DropTarget", false
		shelf.categories[name] = button

		if hint then
			hint(button, categoryHints[name] or name, scope)
		end

		bindButton(button, function()
			return shelf.selectCategory(PresetLayout.tabs[i])
		end, nil, nil, false)

		registry.control(
			button,
			scope,
			"Color.Category." .. PresetLayout.tabs[i],
			button.Text,
			"Color",
			nil,
			actions[button].invoke
		)

		scope:track(button.InputBegan:Connect(function(event)
			shelf.tabPress(button, event)
		end))
	end

	scope:track(shelf.list:GetPropertyChangedSignal("AbsoluteSize"):Connect(shelf.layout))
	scope:track(shelf.root.Destroying:Connect(function()
		shelf.generation += 1
		shelf.rowScope:destroy()
	end))

	local function toggleExpanded(): boolean
		if not shelf.alive() or not shelf.input.widget.Enabled then
			return false
		end

		shelf.unsureExpanded = false
		local available, current = Read.get(pluginInstance, Context.EXPANDED_KEY)
		local desired = not shelf.expanded
		local persisted = false

		if available and (current == nil or type(current) == "boolean") then
			local wrote = pcall(pluginInstance.SetSetting, pluginInstance, Context.EXPANDED_KEY, desired)
			if wrote then
				local confirmed, value = Read.get(pluginInstance, Context.EXPANDED_KEY)
				persisted = confirmed and value == desired
			end
		end

		shelf.close()
		shelf.expanded, shelf.revealing = desired, false
		shelf.rebuild()

		if not persisted then
			shelf.status(false, "Shelf view changed for this session; settings could not be saved.")
		end

		return true
	end
	shelf.toggleExpanded = toggleExpanded

	bindButton(toggleButton, toggleExpanded, nil, nil, false)
	registry.control(
		toggleButton,
		scope,
		"Color.Shelf.Expand",
		"Presets",
		"Color",
		nil,
		actions[toggleButton].invoke
	)

	shelf.rebuild()
	shelf.styleTabs()
	shelf.layoutTabs()
end

return Tabs
