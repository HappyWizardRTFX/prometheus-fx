--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)
local EditorState = require(script.Parent.Parent.Runtime.EditorState)
local Marker = require(script.Parent.IsolationMarker)
local Need = require(script.Parent.GameScriptNeed)
local Scope = require(script.Parent.Parent.ui.Scope)

local Code = {}

local function targetPath(target: Instance): ({ Instance }, Instance)
	local chain: { Instance } = {}
	local root = target
	while root.Parent and root.Parent ~= game do
		table.insert(chain, 1, root)
		root = root.Parent
	end

	return chain, root
end

function Code.watchPath(target: Instance, changed: () -> ()): () -> ()
	local scope = Scope.new()
	local function bind()
		scope:destroy()
		scope = Scope.new()
		local chain = targetPath(target)
		for _, node in chain do
			local parent = node.Parent
			if parent then
				local peers: { [Instance]: RBXScriptConnection } = {}
				local conflicts: { [Instance]: boolean } = {}
				local function watchPeer(peer: Instance)
					if peer == node or peer.Parent ~= parent or peers[peer] then
						return false
					end

					-- An initially unique sibling can make a copied path ambiguous.
					conflicts[peer] = peer.Name == node.Name
					peers[peer] = peer:GetPropertyChangedSignal("Name"):Connect(function()
						local matched = peer.Name == node.Name
						if matched ~= conflicts[peer] then
							conflicts[peer] = matched
							changed()
						end
					end)

					return conflicts[peer]
				end

				for _, peer in parent:GetChildren() do
					watchPeer(peer)
				end

				scope:addCleanup(function()
					for _, connection in peers do
						connection:Disconnect()
					end

					table.clear(peers)
					table.clear(conflicts)
				end)

				scope:track(node:GetPropertyChangedSignal("Name"):Connect(function()
					for peer in peers do
						conflicts[peer] = peer.Name == node.Name
					end

					changed()
				end))

				scope:track(parent.ChildAdded:Connect(function(peer)
					if watchPeer(peer) then
						changed()
					end
				end))

				scope:track(parent.ChildRemoved:Connect(function(peer)
					local connection = peers[peer]
					if connection then
						connection:Disconnect()
						local matched = conflicts[peer]
						peers[peer], conflicts[peer] = nil, nil

						if matched then
							changed()
						end
					end
				end))
			end
		end
	end

	bind()

	local ancestry = target.AncestryChanged:Connect(function()
		if not scope.destroyed then
			bind()
			changed()
		end
	end)

	return function()
		ancestry:Disconnect()
		scope:destroy()
	end
end

local function reference(chain: { Instance }, root: Instance): string?
	local path = if root == workspace then "workspace" else 'game:GetService("ReplicatedStorage")'

	for _, child in chain do
		local parent = child.Parent
		if not parent then
			return nil
		end

		for _, sibling in parent:GetChildren() do
			if sibling ~= child and sibling.Name == child.Name then
				return nil
			end
		end

		path ..= (":WaitForChild(%q, 10)"):format(child.Name)
	end

	return path
end

function Code.forTarget(target: Instance?): string
	if not target then
		return "-- Select an emitter."
	end

	if target:GetAttribute(Marker.attribute) ~= nil or target:GetAttribute(Marker.legacy) ~= nil then
		return "-- Restore Solo before copying client code."
	end

	if
		(target:HasTag(Schema.tag) or target:HasTag(Schema.legacyTag))
		and target:IsDescendantOf(workspace)
		and (
			target:HasTag(Schema.durationTag)
			or (target:IsA("ParticleEmitter") and EditorState.authoredEnabled(target))
		)
	then
		return "-- Plays automatically (Auto play is on)."
	end

	local chain, root = targetPath(target)
	if root:IsA("ServerStorage") or root:IsA("ServerScriptService") then
		return "-- Clients cannot see " .. root.ClassName .. "; move the template to ReplicatedStorage."
	end

	if root ~= workspace and root ~= game:GetService("ReplicatedStorage") then
		return "-- Move the template to ReplicatedStorage or place a copy in Workspace."
	end

	local inPlace = root == workspace
	local path = reference(chain, root)
	local _, count, duration = Need.read(target)
	local lines: { string } = {}

	-- A quoted name can contain a physical newline, ending a line comment.
	local fallback = " ... -- Point to your effect (duplicate siblings)."

	if count or duration then
		local emitter = if inPlace then "emitter" else "clone"
		table.insert(lines, "-- LocalScript (trigger from Server via RemoteEvent)")

		if inPlace then
			table.insert(lines, "local emitter =" .. (if path then " " .. path else fallback))
		else
			table.insert(
				lines,
				if path then "local template = " .. path else "local template, destination =" .. fallback
			)

			table.insert(lines, "local clone = template:Clone()")
			table.insert(lines, "clone.Enabled = false")

			table.insert(
				lines,
				if path
					then "clone.Parent = ... -- BasePart or Attachment at impact"
					else "clone.Parent = destination"
			)
		end

		local delay = target:GetAttribute("EmitDelay")
		if type(delay) == "number" and delay >= 0 and delay < math.huge then
			table.insert(lines, ("task.wait(%s:GetAttribute(%q) or 0)"):format(emitter, "EmitDelay"))
		end

		if count then
			table.insert(lines, ("%s:Emit(%s:GetAttribute(%q))"):format(emitter, emitter, "EmitCount"))
		end

		if duration then
			table.insert(lines, emitter .. ".Enabled = true")

			if inPlace then
				table.insert(lines, 'local duration = emitter:GetAttribute("EmitDuration")')
				table.insert(lines, "local stopAt = os.clock() + duration")
				table.insert(lines, 'emitter:SetAttribute("PFXStreamStopAt", stopAt)')
				table.insert(lines, "task.delay(duration, function()")

				table.insert(
					lines,
					'    if emitter.Parent and emitter:GetAttribute("PFXStreamStopAt") == stopAt then'
				)

				table.insert(lines, '        emitter:SetAttribute("PFXStreamStopAt", nil)')
				table.insert(lines, "        emitter.Enabled = false")
				table.insert(lines, "    end")
				table.insert(lines, "end)")
			else
				table.insert(
					lines,
					("task.delay(%s:GetAttribute(%q), function() %s.Enabled = false end)"):format(
						emitter,
						"EmitDuration",
						emitter
					)
				)
			end
		end

		if not inPlace then
			local streamTime = if duration then '(clone:GetAttribute("EmitDuration") or 0) + ' else ""
			table.insert(
				lines,
				'game:GetService("Debris"):AddItem(clone, '
					.. streamTime
					.. "clone.Lifetime.Max / math.max(clone.TimeScale, 0.01))"
			)
		end

		return table.concat(lines, "\n")
	end

	if target:GetAttribute("RTFXSpawn") == nil and not Schema.hasV2(target) then
		return "-- Native emission needs no PFX runtime."
	end

	if not Schema.readRuntime(target) then
		return "-- Unsupported spawn data version; update the runtime before playing this effect."
	end

	lines = {
		"-- LocalScript (trigger from Server via RemoteEvent)",
		'local PFX = require(game:GetService("ReplicatedStorage"):WaitForChild("PFX", 10))',
	}

	if inPlace then
		table.insert(lines, "local target =" .. (if path then " " .. path else fallback))
		table.insert(lines, "local handle = PFX.play(target)")
	else
		table.insert(lines, "local template =" .. (if path then " " .. path else fallback))
		table.insert(lines, "local target = CFrame.new(0, 5, 0) -- Use the impact position from your game.")
		table.insert(lines, "local handle = PFX.spawn(template, target)")
	end

	return table.concat(lines, "\n")
end

return Code
