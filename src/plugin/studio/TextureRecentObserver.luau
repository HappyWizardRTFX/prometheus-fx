--!strict
local History = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")
local Texture = require(script.Parent.TextureId)
local Platform = require(script.Parent.TexturePlatform)
local Scope = require(script.Parent.Parent.ui.Scope)

local Observer = {}
function Observer.new(scope: Scope.Scope, recent: Texture.Recent, visible: () -> boolean, changed: () -> ())
	local target: ParticleEmitter? = nil
	local last: Texture.TextureRef? = nil
	local listener: RBXScriptConnection? = nil
	local revision = 0
	local function replayed()
		revision += 1
		last = Texture.current(target)
	end

	local function bind(instance: Instance?)
		local emitter = if instance and instance:IsA("ParticleEmitter") then instance else nil
		if emitter == target then
			return
		end

		if listener then
			listener:Disconnect()
			listener = nil
		end

		target = emitter
		replayed()

		if not emitter then
			return
		end

		listener = emitter.Changed:Connect(function(name)
			if name ~= "TextureContent" and name ~= "Texture" then
				return
			end

			local id = Texture.current(emitter)
			if id == last then
				return
			end

			last = id
			revision += 1

			if not id then
				return
			end

			local stamp = revision
			local function current(): boolean
				-- A replicated property change carries no author identity. A native
				-- write can enter personal history only in Solo Edit.
				return not scope.destroyed
					and visible()
					and revision == stamp
					and target == emitter
					and emitter:IsDescendantOf(game)
					and RunService:IsEdit()
					and Platform.isolated()
					and table.find(Selection:Get(), emitter) ~= nil
			end

			task.defer(function()
				-- Native history and property signals can arrive in either order.
				RunService.Heartbeat:Wait()

				if not current() then
					return
				end

				local existing, read = recent.read(true)
				if read and existing[1] == id then
					return
				end

				local known = read and table.find(existing, id)
				if (not known and not Platform.resolveImage(id)) or not current() then
					return
				end

				local promoted = false
				local values = recent.edit(function(list)
					if not current() then
						return nil
					end

					promoted = list[1] ~= id
					return if promoted then Texture.push(list, id) else list
				end)

				if promoted and values and not scope.destroyed then
					changed()
				end
			end)
		end)
	end

	scope:track(History.OnUndo:Connect(replayed))
	scope:track(History.OnRedo:Connect(replayed))

	scope:addCleanup(function()
		bind(nil)
	end)

	local function acknowledge(instance: Instance?, id: Texture.TextureRef)
		if instance == target and Texture.current(target) == id then
			-- An explicit PFX texture edit already owns its Recent update.
			revision += 1
			last = id
		end
	end

	return bind, acknowledge
end

return Observer
