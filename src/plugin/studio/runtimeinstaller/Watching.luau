--!strict
-- Notices changes in the place.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local History = game:GetService("ChangeHistoryService")
local Editors = game:GetService("ScriptEditorService")
local Context = require(script.Parent.Context)

local Watching = {}

-- Connects the events and returns the controller.
function Watching.create(installer: Context.Context)
	local connections = installer.connections
	local changed = installer.changed

	for _, parent in { installer.destination, installer.starterPlayer :: any } do
		table.insert(connections, parent.ChildAdded:Connect(changed))
		table.insert(connections, parent.ChildRemoved:Connect(changed))
	end

	table.insert(connections, History.OnUndo:Connect(changed))
	table.insert(connections, History.OnRedo:Connect(changed))

	table.insert(
		connections,
		(installer.options.documentChanges or Editors.TextDocumentDidChange):Connect(
			function(document: ScriptDocument)
				-- Command Bar documents have no backing script, despite the API dump's
				-- nonoptional GetScript signature. Closed documents may also reject reads.
				local ok, source = pcall(function(): LuaSourceContainer?
					return document:GetScript()
				end)
				if
					ok
					and source
					and (
						(
							installer.root
							and (source == installer.root or source:IsDescendantOf(installer.root))
						)
						or (installer.bootstrap and (source == installer.bootstrap or source:IsDescendantOf(
							installer.bootstrap
						)))
						or (installer.legacyRoot and (source == installer.legacyRoot or source:IsDescendantOf(
							installer.legacyRoot
						)))
						or (
							installer.legacyBoot
							and (
								source == installer.legacyBoot or source:IsDescendantOf(installer.legacyBoot)
							)
						)
					)
				then
					local updated, issue = pcall(changed :: () -> any)
					if not updated then
						warn("PFX could not update the game script review: " .. ErrorText.clean(issue))
					end
				end
			end
		)
	)

	return installer.controller
end

return Watching
