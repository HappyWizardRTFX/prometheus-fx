--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Properties = require(script.Parent.ParticleProperties)
local Beta = require(script.Parent.ParticleBetaProperties)
local Temporary = require(script.Parent.TemporaryPreview)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Overrides = require(script.Parent.TextureOverrides)
local Flipbook = require(script.Parent.FlipbookProperties)
local SourceEnabled = require(script.Parent.SourceEnabled)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Http = game:GetService("HttpService")

local Copy = {}
local availableProperties: { string }? = nil
local function optional(): { string }
	if availableProperties then
		return availableProperties
	end

	local properties: { string } = {}
	local probe: any = Instance.new("ParticleEmitter")

	for _, key in Beta.names do
		if pcall(function()
			local value = probe[key]
			probe[key] = value
		end) then
			table.insert(properties, key)
		end
	end

	probe:Destroy()
	availableProperties = properties
	return properties
end

export type Copy = {
	container: Folder,
	emitter: ParticleEmitter,
	sync: () -> boolean,
	setFlipbook: (Flipbook.Patch?) -> (),
	setLabelVisible: (boolean) -> (),
	close: () -> (),
}

-- Texture try-on reuses the in-place carrier with a session texture. The
-- source Texture is then never copied over the override.
export type Options = {
	texture: (string | Content)?,
	flipbook: Flipbook.Patch?,
	containerName: string?,
	emitterSuffix: string?,
	labelText: string?,
	preferredParent: ((Instance) -> Instance?)?,
}

function Copy.new(source: ParticleEmitter, options: Options?): Copy
	local settings: Options = options or {}

	assert(
		source:IsDescendantOf(workspace) and not Temporary.is(source),
		"Select a working emitter in Workspace."
	)

	local parent = source.Parent
	assert(
		parent and (Schema.isPartContainer(parent) or parent:IsA("Attachment")),
		"The emitter needs a Part or Attachment."
	)

	local container = Instance.new("Folder")
	container.Archivable, container.Name =
		false, settings.containerName or "Prometheus FX Temporary Lifetime Preview"
	container:SetAttribute(Identity.temporary.attribute, true)
	container:SetAttribute(Identity.temporary.formatKey, Identity.temporary.format)
	container:SetAttribute(Identity.temporary.session, Http:GenerateGUID(false))

	-- Inherited temporary markers exclude a subtree from editing; they do not
	-- establish who created an individual descendant.
	local owned: { [Instance]: boolean } = { [container] = true }
	local function retire(object: Instance): boolean
		return Temporary.retire(owned, object)
	end

	local connections: { RBXScriptConnection } = {}
	local carrierLink: RBXScriptConnection? = nil
	local closed, retiring = false, false
	local override = settings.texture
	local overrideFlipbook = settings.flipbook
	local flipbookDirty = true
	local dirty: { [string]: boolean? } = {}

	if override == nil then
		dirty.Texture = true
	end

	for _, property in Properties do
		if not Flipbook.managed[property] then
			dirty[property] = true
		end
	end

	local sourceLease: SourceEnabled.Lease? = nil
	local function close()
		assert(not retiring, "Temporary preview cleanup is already running.")
		retiring = true

		local ok, problem = pcall(function()
			if not closed then
				closed = true

				if carrierLink then
					carrierLink:Disconnect()
					carrierLink = nil
				end

				for _, connection in connections do
					connection:Disconnect()
				end

				table.clear(connections)

				if sourceLease then
					SourceEnabled.release(sourceLease)
					sourceLease = nil
				end
			end

			Temporary.retireAll(owned, container, settings.preferredParent)
		end)

		retiring = false

		if not ok or next(owned) then
			for object in owned do
				if object:IsA("ParticleEmitter") then
					pcall(function()
						object.Enabled, object.Rate = false, 0
						object:Clear()
					end)
				end
			end
		end

		if not ok then
			error(problem, 0)
		end

		assert(next(owned) == nil, "Temporary preview cleanup could not move an external descendant safely.")
	end

	local anchor: BasePart? = nil
	local carrierSource: BasePart? = nil
	local carrierDirty = false
	local attachment: Attachment? = nil
	local attachmentSource: Attachment? = nil

	local function removeSourceMetadata(object: Instance)
		for name in object:GetAttributes() do
			object:SetAttribute(name, nil)
		end

		for _, tag in object:GetTags() do
			object:RemoveTag(tag)
		end

		object:SetAttribute(Identity.temporary.attribute, true)
		object.Archivable = false
	end

	local emitter = Instance.fromExisting(source) :: ParticleEmitter
	removeSourceMetadata(emitter)
	emitter.Enabled, emitter.Rate = false, 0

	local label = Instance.new("BillboardGui")
	owned[emitter], owned[label] = true, true

	local function syncCarrier(current: Instance)
		local candidate = if current:IsA("BasePart")
			then current
			else current:FindFirstAncestorWhichIsA("BasePart")
		local base = if candidate and Schema.isPartContainer(candidate) then candidate :: BasePart else nil
		if not anchor or carrierSource ~= base or carrierDirty then
			local old = anchor
			local fresh = (if base then Instance.fromExisting(base) else Instance.new("Part")) :: BasePart
			owned[fresh] = true
			removeSourceMetadata(fresh)
			fresh.Name = "Temporary carrier"
			fresh.Anchored, fresh.CanCollide, fresh.CanTouch, fresh.CanQuery = true, false, false, false
			fresh.Transparency, fresh.Parent = 1, container

			anchor, carrierSource, carrierDirty = fresh, base :: BasePart?, false

			if carrierLink then
				carrierLink:Disconnect()
			end

			carrierLink = if base
				then base.Changed:Connect(function(property)
					if property == "MeshId" or property == "MeshContent" then
						carrierDirty = true
					end
				end)
				else nil

			if attachment then
				attachment.Parent = fresh
			end

			emitter.Parent, label.Parent = attachment or fresh, fresh

			if old then
				assert(retire(old), "Temporary carrier cleanup could not preserve an external descendant.")
			end
		end

		local active = anchor :: BasePart

		if base then
			active.Size, active.CFrame = base.Size, base.CFrame

			if source.VelocityInheritance ~= 0 then
				active.AssemblyLinearVelocity = base.AssemblyLinearVelocity
				active.AssemblyAngularVelocity = base.AssemblyAngularVelocity
			end

			if base:IsA("Part") and active:IsA("Part") then
				active.Shape = base.Shape
			end
		else
			active.CFrame = if current:IsA("Bone")
				then current.TransformedWorldCFrame
				else (current :: Attachment).WorldCFrame
		end

		if current:IsA("Attachment") then
			if attachmentSource ~= current or not attachment then
				local old = attachment
				local fresh = if current:IsA("Bone")
					then Instance.new("Attachment")
					else Instance.fromExisting(current) :: Attachment
				owned[fresh] = true
				removeSourceMetadata(fresh)

				fresh.Parent = active
				attachment = fresh
				attachmentSource = current
				emitter.Parent = attachment

				if old then
					assert(
						retire(old),
						"Temporary attachment cleanup could not preserve an external descendant."
					)
				end
			end

			(attachment :: Attachment).CFrame = if current:IsA("Bone")
				then active.CFrame:ToObjectSpace(current.TransformedWorldCFrame)
				elseif current.Parent == base then current.CFrame
				else active.CFrame:ToObjectSpace(current.WorldCFrame)
		else
			emitter.Parent = active

			if attachment then
				assert(
					retire(attachment),
					"Temporary attachment cleanup could not preserve an external descendant."
				)
			end

			attachment, attachmentSource = nil, nil
		end
	end

	local ok, problem = pcall(function()
		syncCarrier(parent)
		emitter.Name, emitter.Archivable =
			source.Name .. (settings.emitterSuffix or " (temporary lifetime)"), false

		for _, property in Properties do
			if not Flipbook.managed[property] then
				pcall(function()
					(emitter :: any)[property] = (source :: any)[property]
				end)
			end
		end

		if override then
			emitter.TextureContent = if type(override) == "string"
				then Content.fromUri(override)
				else override
			Flipbook.sync(source, emitter, overrideFlipbook)
			emitter.Rate, emitter.Enabled = source.Rate, source.Enabled
		else
			Overrides.appearance(source, emitter)
			emitter.Rate, emitter.Enabled = 0, false
		end

		label.Name, label.Archivable = "TemporaryLabel", false
		label.Enabled = false
		label.Size, label.StudsOffset, label.AlwaysOnTop =
			UDim2.fromOffset(180, 24), Vector3.new(0, 2, 0), true

		local text = Instance.new("TextLabel")
		owned[text] = true
		text.BackgroundColor3, text.BackgroundTransparency = Color3.fromRGB(40, 34, 15), 0.15
		text.Text, text.TextColor3, text.TextSize =
			settings.labelText or "Temporary lifetime copy", Color3.fromRGB(255, 205, 85), 12
		text.Size, text.Parent = UDim2.fromScale(1, 1), label

		if not override then
			sourceLease = SourceEnabled.new(source, close)
		end

		container.Parent = workspace
	end)

	if not ok then
		close()
		error(problem)
	end

	local allow: { [string]: boolean } = {}

	if override then
		allow.Enabled, allow.Rate = true, true
	else
		allow.Texture, allow.TextureContent = true, true
	end

	for _, property in Properties do
		if property ~= "Lifetime" or override ~= nil then
			allow[property] = true
		end
	end

	for _, property in optional() do
		allow[property] = true
	end

	table.insert(
		connections,
		source.Changed:Connect(function(property)
			if Flipbook.managed[property] then
				flipbookDirty = true
			elseif allow[property] then
				dirty[property] = true
			end
		end)
	)

	local lastDisplay: ParticleEmitter? = nil
	local lastDisplayContent: Content? = nil
	local lastPatch: Flipbook.Patch? = nil
	local function sync(): boolean
		local current = source.Parent
		if
			closed
			or (not override and not SourceEnabled.owns(source))
			or not container.Parent
			or not emitter.Parent
			or not source:IsDescendantOf(workspace)
			or not current
			or not (Schema.isPartContainer(current) or current:IsA("Attachment"))
		then
			return false
		end

		local patch = if override then overrideFlipbook else Overrides.patch(source)

		if not override then
			local display = Overrides.copy(source)
			local content = if display then display.TextureContent else nil
			if
				dirty.Texture
				or dirty.TextureContent
				or display ~= lastDisplay
				or content ~= lastDisplayContent
			then
				lastPatch, flipbookDirty = patch, false
				Overrides.appearance(source, emitter)
				lastDisplay, lastDisplayContent = display, content
				dirty.Texture, dirty.TextureContent = nil, nil
			else
				local modifier = (display or source).LocalTransparencyModifier
				if emitter.LocalTransparencyModifier ~= modifier then
					emitter.LocalTransparencyModifier = modifier
				end
			end
		end

		if flipbookDirty or lastPatch ~= patch then
			lastPatch, flipbookDirty = patch, false
			Flipbook.sync(source, emitter, patch)
		end

		if next(dirty) then
			-- A TimeScale/colour edit must not re-copy Lifetime over the Player's
			-- held cohort. An actual source Lifetime edit still supersedes it.
			local changes = dirty
			dirty = {}

			for property in changes do
				pcall(function()
					(emitter :: any)[property] = (source :: any)[property]
				end)
			end
		end

		-- Clock ownership cannot depend on the delivery order of Changed.
		if emitter.TimeScale ~= source.TimeScale then
			emitter.TimeScale = source.TimeScale
		end

		syncCarrier(current)
		return true
	end

	local synced, result = pcall(sync)
	if not synced or not result then
		close()
		error("Temporary copy source became unavailable: " .. ErrorText.clean(result))
	end

	return {
		container = container,
		emitter = emitter,
		sync = sync,

		setFlipbook = function(patch: Flipbook.Patch?)
			overrideFlipbook = patch
			flipbookDirty = true
			sync()
		end,

		close = close,

		setLabelVisible = function(visible: boolean)
			if not closed then
				label.Enabled = visible
			end
		end,
	}
end

return Copy
