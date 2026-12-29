--!strict
-- Decides what the panel shows after the selection changes.
local Selection = game:GetService("Selection")
local TextureId = require(script.Parent.Parent.studio.TextureId)
local TextureDragData = require(script.Parent.Parent.studio.TextureDragData)
local Context = require(script.Parent.Context)

local SelectionFlow = {}

-- Chooses between the editor, the group card and the collapsed panel.
function SelectionFlow.create(app: Context.Context)
	local preferences = app.preferences
	local widget = app.widget
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local controller = app.controller
	local inspector = app.inspector
	local bind = app.bind

	app.applySelection = function()
		if app.paths then
			app.paths.invalidate()
		end

		if app.cleaned then
			return
		end

		if not preferences.panelOpen then
			return
		end

		if groupEdit.gesture then
			return
		end

		local grouped = app.groupSelection.result and #app.groupSelection.result.members > 1
		local wasGroup, wasEditing = app.groupMode, groupEdit.open
		local roots = app.groupSelection.roots

		-- The resolver never descends into an explicitly selected emitter. It cannot become a group.
		local singleEmitter = #roots == 1 and roots[1]:IsA("ParticleEmitter")

		-- Attribute writes re-inspect the same roots while retaining their known
		-- roster. Only a new unresolved selection needs the preparing group view;
		-- a transient refresh must not cancel an editor gesture on its own write.
		local unresolved = app.groupSelection.pending and app.groupSelection.result == nil
		app.groupMode = (unresolved and not singleEmitter) or grouped == true
		local selected, nextTarget, verified = app.explorerSelection.observe(app.groupMode)
		groupEdit.order.set(selected, verified)

		if groupEdit.open then
			if app.groupMode and #groupEdit.order.members() > 1 then
				local compareChanged = groupEdit.flushPending

				-- Member or anchor changes are incremental; refresh(true) stays a full rebuild.
				local primary = groupEdit.refresh(false)
				if primary ~= controller.target or (primary and not controller.session) then
					bind(primary)
				elseif compareChanged then
					app.render()
				else
					app.renderPending = true
				end

				return
			end

			groupEdit.clear()
		end

		if app.groupMode then
			if not wasGroup then
				app.wheel.finish(false)
				app.input:finish(true)

				for _, field in inspector.fields do
					inspector.cancelDraft(field)
				end

				if app.spawnEditor then
					app.spawnEditor.cancelDrafts()
				end

				if colorContext.gradient then
					colorContext.gradient.timeDraft.cancel()
					colorContext.gradient.hexDraft.cancel()
				end

				app.closeOverlays()

				if app.textureEditor then
					app.textureEditor.deactivate()
				end

				app.graph:cancelGeometry()
				app.pendingFit, app.pendingNormalize, app.pendingRefit = false, false, false
				app.lifeStrip.setActive(false)
				app.shortcuts:release()
			end

			-- A successful bind renders the new group from apply. Opening the
			-- panel also renders, even when there was no single session to release.
			local rendered = app.selectionSessions.releasePreview()

			if grouped and (not widget.Enabled or app.compact) then
				app.setOpen(true)
			elseif not rendered then
				app.render()
			end

			return
		end

		local sameOpened = app.openedContext ~= nil and #app.openedContext == #selected

		if app.openedContext then
			for i, item in selected do
				if app.openedContext[i] ~= item then
					sameOpened = false
					break
				end
			end
		end

		if not sameOpened or nextTarget then
			app.openedContext = nil
		end

		if not preferences.panelOpen then
			return
		end

		-- With Texture open on an emitter, picking a texture-bearing
		-- object in Explorer keeps the emitter and offers that texture in one click.
		local offered = false

		if
			not nextTarget
			and app.module == "Texture"
			and app.textureEditor
			and #selected == 1
			and controller.target
			and controller.target:IsDescendantOf(game)
		then
			local source = selected[1]
			local image = TextureDragData.instance(source)
			if image then
				offered = true
				nextTarget = controller.target
				local editor = app.textureEditor
				editor.controls.offerSource({
					label = source.Name,
					uri = TextureId.uri(image),

					apply = function(): boolean
						return editor.controls.applyId(image)
					end,
				})
			end
		end

		if not offered and app.textureEditor then
			app.textureEditor.controls.offerSource(nil)
		end

		local policy = if nextTarget or sameOpened
			then "Full"
			else if #selected == 0 then preferences.emptySelection else preferences.otherSelection
		if not nextTarget and policy == "Hide" then
			local visible = false
			if widget.Enabled ~= visible or not app.compact then
				app.setOpen(visible, true)
			end

			return
		end

		if
			not nextTarget
			and (policy == "Full" or policy == "Keep")
			and controller.target
			and controller.target:IsDescendantOf(game)
		then
			nextTarget = controller.target
		end

		if
			wasEditing
			or nextTarget ~= controller.target
			or (nextTarget ~= nil and not controller.session)
		then
			bind(nextTarget)
		end

		if not widget.Enabled or app.compact then
			app.setOpen(true)
		end

		if wasGroup then
			app.render()
		end
	end
end

-- Reads the selection again, or everything, when something changed outside.
function SelectionFlow.connect(app: Context.Context)
	local preferences = app.preferences
	local groupEdit = app.groupEdit
	local graph = app.graph
	local controller = app.controller
	local explorerSelection = app.explorerSelection
	local bind = app.bind

	app.refreshSelection = function(selected: { Instance }?)
		if app.cleaned then
			return
		end

		app.spawnPreview:selectionChanged()

		if app.previewActions then
			app.previewActions:selectionChanged()
		end

		if not app.groupSelection:set(selected or Selection:Get(), preferences.panelOpen) then
			app.applySelection()
		end
	end

	local function refresh()
		app.wheel.finish(false)

		if groupEdit.open then
			local primary = groupEdit.refresh(true)
			if controller.target ~= primary then
				bind(primary)
			elseif controller.session then
				controller:refresh()
				graph:fit(false)
			end

			return
		end

		app.input:finish(true)

		if controller.session and controller.session.ending then
			controller.session:settle()
		end

		if
			explorerSelection.target() ~= controller.target
			and (
				explorerSelection.target() ~= nil
				or (
					if #Selection:Get() == 0
						then preferences.emptySelection ~= "Full"
						else preferences.otherSelection ~= "Keep"
				)
			)
		then
			bind(explorerSelection.target())
		elseif controller.session then
			controller:refresh()
			graph:fit(false)
		end
	end
	app.refresh = refresh
end

return SelectionFlow
