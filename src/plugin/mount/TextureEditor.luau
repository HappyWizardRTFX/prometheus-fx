--!strict
-- Creates the Texture page.
local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")
local TextureView = require(script.Parent.Parent.ui.TextureView)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local SelectionEmitters = require(script.Parent.Parent.studio.SelectionEmitters)
local Context = require(script.Parent.Context)

local TextureEditor = {}

-- Defines how the Texture page is created.
function TextureEditor.create(app: Context.Context)
	local pluginInstance = app.pluginInstance
	local scope = app.scope
	local uiHistory = app.uiHistory
	local preferences = app.preferences
	local groupEdit = app.groupEdit
	local input = app.input
	local controller = app.controller

	local function createTextureEditor()
		local recentRecording = "PrometheusFX.TextureRecent"

		local recentUndo = require(script.Parent.Parent.studio.GradientHistory).new(
			pluginInstance,
			function() end,
			nil,
			{
				recording = recentRecording,
				folder = "Prometheus FX Recent Undo",
				subject = "Recent",
				record = uiHistory.record,
			}
		)

		scope:addCleanup(recentUndo.close)
		uiHistory.guardNative(recentRecording, recentUndo.prepareSetting)

		app.textureEditor = TextureView.new(
			app.uiHost,
			scope,
			input,
			app.view.hint,
			app.openSettings,
			nil,
			nil,
			app.textureRecent,
			function()
				return { preferences.shortcuts.FitAll, preferences.shortcuts.FitSelection }
			end,
			{
				record = recentUndo.changeSetting,

				notice = function(message, changed)
					app.actionNotice.show(
						message,
						changed,
						input:position(app.overlays) + Vector2.new(0, 16),
						nil,
						true
					)
				end,
			},
			function()
				local roots = table.clone(app.groupSelection.roots)
				local epoch = app.groupSelection.epoch
				local editing = groupEdit.open

				return function()
					return app.groupSelection.epoch == epoch
						and (if editing then groupEdit.open and app.module == "Texture" else not app.groupMode)
						and SelectionEmitters.same(roots, Selection:Get())
				end
			end,
			function()
				if not groupEdit.open or app.module ~= "Texture" or not groupEdit.roster then
					return nil, nil
				end

				local members = {}

				for _, entry in groupEdit.roster.eligible do
					table.insert(members, entry.emitter)
				end

				return members,
					function(instance)
						return instance:IsA("ParticleEmitter") and GroupAuthoring.blocked(instance) == nil
					end
			end,
			{
				sync = function()
					return preferences.flipbookSync
				end,

				memory = require(script.Parent.Parent.studio.TextureGridMemory).new(pluginInstance),
				record = uiHistory.record,

				quickTarget = function(): TextureView.QuickTarget?
					if app.cleaned or not app.widget.Enabled or app.compact or RunService:IsRunning() then
						return nil
					end

					local roots = Selection:Get()
					local roster = if groupEdit.open
							and not app.groupSelection.pending
							and SelectionEmitters.same(app.groupSelection.roots, roots)
						then groupEdit.roster
						else nil
					local target = if roster then roster.primary else app.explorerSelection.target(roots)

					if not target or not target:IsA("ParticleEmitter") then
						return nil
					end

					local members: { Instance }? = nil

					if roster then
						local eligible: { Instance } = {}
						for _, entry in roster.eligible do
							table.insert(eligible, entry.emitter)
						end

						members = eligible
					end

					local parent = target.Parent

					return {
						target = target,
						members = members,

						allowed = function(member)
							return member:IsA("ParticleEmitter") and GroupAuthoring.blocked(member) == nil
						end,

						current = function()
							return not app.cleaned
								and target.Parent == parent
								and not RunService:IsRunning()
								and SelectionEmitters.same(roots, Selection:Get())
								and (not roster or groupEdit.roster == roster)
						end,
					}
				end,

				quickOpen = function(target)
					if target and controller.target ~= target then
						app.refreshSelection()
					end

					if target and controller.target ~= target then
						return false
					end

					return app.module == "Texture" or app.switchModule("Texture")
				end,
			},
			require(script.Parent.Parent.studio.TextureGalleryStorage).new(pluginInstance),
			app.acknowledgeTextureRecent
		)

		app.textureEditor.controller.preview.setLabelVisible(preferences.textureCopyLabel)
		app.textureEditor.root.Position = UDim2.fromOffset(preferences.railWidth, 0)
		app.textureEditor.root.Size = UDim2.new(1, -preferences.railWidth, 1, 0)
		app.modules.Texture = {
			root = app.textureEditor.root,

			render = function()
				app.textureEditor.render(controller.target)
			end,

			typing = function()
				local flipbook = app.textureEditor.flipbook
				return app.textureEditor.source:IsFocused() or (flipbook ~= nil and flipbook.typing())
			end,

			fit = app.textureEditor.fit,
		}
	end
	app.createTextureEditor = createTextureEditor
end

return TextureEditor
