--!strict
-- The Panel page: selection, help addresses and Reset all settings.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local Context = require(script.Parent.Context)

local PanelPage = {}

-- What the panel does when no emitter is selected.
function PanelPage.createSelection(window: Context.Context)
	local scope = window.scope
	local card = window.card

	window.pathsCard = card("Theme", "PathSettings", 324)
	local selectionCard = card("Panel", "SelectionPolicy", 158)
	Cards.label(selectionCard, "When the selection isn't an emitter", 5)

	local selectionHint = Cards.label(selectionCard, "Nothing selected, or a Part, Model or other object", 24)
	selectionHint.TextColor3 = Gui.colors.muted

	local policyChoices = Cards.choices(
		selectionCard,
		scope,
		"SelectionPolicy",
		{
			{ "Keep", "Keep the editor" },
			{ "HideEmpty", "Hide when nothing is selected" },
			{ "Hide", "Hide" },
		},
		47,
		function(value)
			return window.invoke("SelectionPolicy", value)
		end
	)
	window.policyChoices = policyChoices

	require(script.Parent.Parent.PanelPolicyPictures).mount(policyChoices.buttons, scope, window.prefs)
end

-- Addresses to copy, and Reset all settings.
function PanelPage.createSupport(window: Context.Context)
	local scope = window.scope
	local input = window.input

	local support = window.card("Panel", "CommunityHelp", 214)
	Cards.label(support, "Community & help", 4)

	local directions =
		Cards.label(support, "Discord, docs and updates are linked on our Roblox profile.", 25, 30)
	directions.TextWrapped = true

	local function addressField(name: string, caption: string, url: string, top: number)
		Cards.label(support, caption, top, 15)

		local field = Gui.textbox(support, {
			Name = name,
			Text = url,
			TextEditable = false,
			TextWrapped = true,
			TextSize = 11,
			Position = UDim2.fromOffset(10, top + 16),
			Size = UDim2.new(1, -20, 0, 34),
			ZIndex = 93,
		})
		field.TextColor3 = Gui.colors.accent

		local notice = Gui.frame(support, {
			Name = name .. "Notice",
			Position = UDim2.fromOffset(10, top + 51),
			Size = UDim2.new(1, -20, 0, 22),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 94,
		})
		local icon = Icons.mount(notice, "Check", Gui.colors.accent, 14)
		icon.Position = UDim2.new(0, 7, 0.5, 0)

		Gui.label(notice, {
			Text = "Selected — press Ctrl+C, then paste it in your browser.",
			TextSize = 10,
			TextWrapped = true,
			Position = UDim2.fromOffset(18, 0),
			Size = UDim2.new(1, -18, 1, 0),
			ZIndex = 95,
		})

		local timer: thread? = nil
		scope:addCleanup(function()
			if timer then
				task.cancel(timer)
			end
		end)

		scope:track(field.Focused:Connect(function()
			if timer then
				task.cancel(timer)
			end

			notice.Visible = true
			timer = task.delay(4, function()
				timer = nil
				notice.Visible = false
			end)

			task.defer(function()
				if not scope.destroyed and field:IsFocused() then
					field.CursorPosition = #field.Text + 1
					field.SelectionStart = 1
				end
			end)
		end))
	end

	addressField("ProfileAddress", "Roblox profile", "https://www.roblox.com/users/10672143927/profile", 55)
	addressField(
		"CreatorStoreAddress",
		"Creator Store",
		"https://create.roblox.com/store/asset/104544525345678",
		134
	)

	local resetPreferences = Gui.button(
		window.pages.Panel,
		"Reset all settings",
		{ Name = "ResetAllSettings", Size = UDim2.new(1, -6, 0, 30), ZIndex = 93 }
	)
	window.resetPreferences = resetPreferences
	window.add("Panel", resetPreferences, 30)

	local function requestReset(anchor: TextButton?)
		if not input then
			return false
		end

		local target = anchor or resetPreferences

		return require(script.Parent.Parent.ConfirmDialog)
			.get(input)
			.show(target, "Reset all settings?", "Reset all settings", "Reset", function(yes)
				return not yes or window.invoke("ResetAllSettings")
			end, target)
	end
	window.requestReset = requestReset

	Registry.control(
		resetPreferences,
		scope,
		"Settings.ResetAll",
		resetPreferences.Text,
		"Panel",
		"ResetBinding",
		function()
			return requestReset()
		end
	)

	scope:track(resetPreferences.Activated:Connect(function()
		requestReset()
	end))
end

return PanelPage
