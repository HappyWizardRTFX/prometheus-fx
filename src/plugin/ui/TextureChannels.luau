--!strict
-- One view, two original ImageLabels, one derived atlas. No authored state.
local Assets = game:GetService("AssetService")
local Tokens = require(script.Parent.ThemeTokens)

local white = Tokens.dark.white
local black = Tokens.dark.black
local channelTint = Tokens.channelTint
local alphaBacking = Tokens.channelAlphaBacking

local Pixels = require(script.Parent.TextureChannelPixels)

local Channels = {}
local ORIGINAL = Pixels.Original
local ALPHA_FALLBACK_NOTE = "Inverted alpha: black = opaque, white = clear"

export type Mode = "original" | "exact" | "tint" | "alphaInverted" | "none"

export type Ports = {
	open: (Content) -> EditableImage?, -- yields, transfers ownership of its result
	create: (Vector2) -> EditableImage?, -- must not yield
	timeout: number?,
}

local default: Ports = {
	open = function(content)
		return Assets:CreateEditableImageAsync(content)
	end,

	create = function(size)
		return Assets:CreateEditableImage({ Size = size })
	end,
}

type Snapshot = { source: buffer, size: Vector2 }
type Job = { key: any, source: Content, timer: thread?, reread: boolean? }
type Target = { host: ImageLabel, transparency: number, layer: ImageLabel? }

local function read(image: EditableImage): Snapshot
	local size = image.Size
	assert(size.X > 0 and size.Y > 0 and size.X <= 1024 and size.Y <= 1024, "Unsupported resolution")
	local bytes = image:ReadPixelsBuffer(Vector2.zero, size)
	assert(buffer.len(bytes) == size.X * size.Y * 4, "Unexpected RGBA length")

	return { source = bytes, size = size }
end

-- Preserve the actual source, including ImageContent, IsLoaded, visibility and geometry.
-- Parent ImageTransparency affects its own image, not the child. Never alpha-over the source.
local function mount(target: Target): ImageLabel
	local existing = target.layer
	if existing then
		return existing
	end

	local host = target.host
	local layer = Instance.new("ImageLabel")
	target.layer = layer
	layer.Name = "ChannelPreview"
	layer:SetAttribute("PFXUserColor", true)
	layer.Active, layer.Interactable, layer.BorderSizePixel = false, false, 0
	layer.BackgroundTransparency, layer.BackgroundColor3 = 1, white
	layer.Size, layer.ZIndex = UDim2.fromScale(1, 1), host.ZIndex
	layer.ScaleType, layer.ResampleMode = host.ScaleType, host.ResampleMode
	layer.ImageColor3, layer.ImageTransparency = white, 0
	layer.Parent = host

	return layer
end

local function applyLayer(
	target: Target,
	content: Content,
	imageColor: Color3,
	backgroundColor: Color3,
	backgroundTransparency: number
)
	local host = target.host
	local layer = mount(target)
	layer.ZIndex = host.ZIndex
	layer.ScaleType, layer.ResampleMode = host.ScaleType, host.ResampleMode
	layer.ImageContent = content
	layer.ImageColor3 = imageColor
	layer.ImageTransparency = 0
	layer.BackgroundColor3 = backgroundColor
	layer.BackgroundTransparency = backgroundTransparency
end

local function canFallbackUri(source: Content): boolean
	return source.SourceType == Enum.ContentSourceType.Uri and (source.Uri or "") ~= ""
end

function Channels.new(
	image: ImageLabel,
	sheet: ImageLabel,
	current: () -> (any, Content?, boolean),
	changed: (string, number) -> (),
	supplied: Ports?
)
	local ports = supplied or default
	local targets: { Target } = {
		{ host = image, transparency = image.ImageTransparency },
		{ host = sheet, transparency = sheet.ImageTransparency },
	}

	local wanted, shown = ORIGINAL, ORIGINAL
	local pending: Job? = nil
	local cache: Snapshot? = nil
	local scratch: buffer? = nil
	local output: EditableImage? = nil
	local key: any = nil
	local issue: string? = nil
	local note: string? = nil
	local mode: Mode = "original"
	local unreadableSource: Content? = nil

	local closed, hidden = false, false
	local opening = 0

	local function message(): string
		return issue or note or (if pending then "Preparing channel preview..." else "")
	end

	local function cancelTimer(job: Job)
		local timer = job.timer
		job.timer = nil

		if timer then
			pcall(task.cancel, timer)
		end
	end

	local function clear()
		local job = pending
		pending, key, cache, scratch, issue, note, unreadableSource = nil, nil, nil, nil, nil, nil, nil
		wanted, shown, mode = ORIGINAL, ORIGINAL, "original"

		if job then
			cancelTimer(job)
		end

		for _, target in targets do
			local layer = target.layer
			target.layer = nil

			if layer then
				layer:Destroy()
			end

			if hidden then
				target.host.ImageTransparency = target.transparency
			end
		end

		hidden = false

		if output then
			output:Destroy()
			output = nil
		end
	end

	local function invalidate()
		if key ~= nil or issue or note then
			clear()
			changed("", ORIGINAL)
		end
	end

	local function hideOriginals()
		if hidden then
			return
		end

		hidden = true

		for _, target in targets do
			target.transparency = target.host.ImageTransparency
			target.host.ImageTransparency = 1
		end
	end

	local function live(job: Job): boolean
		if pending ~= job or closed then
			return false
		end

		local ok, now, source = pcall(current)
		if not ok or now ~= job.key or source ~= job.source then
			invalidate()
			return false
		end

		return true
	end

	local function fail(job: Job, reason: string)
		if live(job) then
			clear()
			issue = reason
			changed(message(), wanted)
		end
	end

	local function acquire(job: Job): Snapshot?
		local source = job.source
		if source.SourceType == Enum.ContentSourceType.Object then
			local borrowed = source.Object
			if borrowed and borrowed:IsA("EditableImage") then
				return read(borrowed :: EditableImage)
			end

			return nil
		end

		if source.SourceType ~= Enum.ContentSourceType.Uri then
			return nil
		end

		if opening >= 2 then
			fail(job, "Previous channel previews are still loading. Try again.")
			return nil
		end

		job.timer = task.delay(ports.timeout or 5, function()
			job.timer = nil
			fail(job, "Channel preview timed out. Showing the original.")
		end)

		opening += 1
		local opened, owned = pcall(ports.open, source)
		opening -= 1
		cancelTimer(job)

		if not opened or not owned then
			return nil
		end

		-- Never cancel an engine call that may still return an owned image.
		local ok, result = pcall(function()
			return if live(job) then read(owned) else nil
		end)

		owned:Destroy()
		return if ok then result else nil
	end

	local function convert(job: Job, source: buffer, dst: buffer, mask: number): boolean
		local count, offset = buffer.len(source) / 4, 0
		local deadline = os.clock() + 0.002

		while offset < count do
			local length = math.min(count - offset, 32768)
			Pixels.convert(source, dst, mask, offset, length)
			offset += length
			if offset < count and os.clock() >= deadline then
				task.wait()

				if not live(job) or wanted ~= mask or job.reread then
					return false
				end

				deadline = os.clock() + 0.002
			end
		end

		return live(job)
	end

	local function publish(job: Job, data: Snapshot, dst: buffer, mask: number)
		local imageOut = output or ports.create(data.size)
		if not imageOut then
			fail(job, "Could not allocate a channel preview. Showing the original.")
			return
		end

		output = imageOut
		imageOut:WritePixelsBuffer(Vector2.zero, data.size, dst)
		local content = Content.fromObject(imageOut)

		for _, target in targets do
			applyLayer(target, content, white, white, 1)
		end

		hideOriginals()
		shown, pending, issue, note, mode = mask, nil, nil, nil, "exact"
		changed(message(), wanted)
	end

	local function applyFallback(source: Content, mask: number)
		if mask == Pixels.A then
			for _, target in targets do
				applyLayer(target, source, black, alphaBacking, 0)
			end

			hideOriginals()
			shown, pending, issue, note, mode = mask, nil, nil, ALPHA_FALLBACK_NOTE, "alphaInverted"
		else
			local color = channelTint[bit32.band(mask, Pixels.R + Pixels.G + Pixels.B)] or white

			for _, target in targets do
				applyLayer(target, source, color, white, 1)
			end

			hideOriginals()
			shown, pending, issue, note, mode = mask, nil, nil, nil, "tint"
		end

		changed(message(), wanted)
	end

	local function run(job: Job)
		while live(job) do
			local data = cache or (if unreadableSource == job.source then nil else acquire(job))

			if not live(job) then
				return
			end

			if not data then
				local mask = wanted

				-- Built-in .dds files and non-owned assets cannot be read as pixels.
				-- Colour masks preview through a tinted overlay; solo Alpha renders
				-- inverted (black = opaque over opaque light backing).
				if
					canFallbackUri(job.source)
					and (mask == Pixels.A or bit32.band(mask, Pixels.R + Pixels.G + Pixels.B) ~= 0)
				then
					unreadableSource = job.source
					applyFallback(job.source, mask)
					return
				end

				fail(job, "Channel data unavailable. Showing the original.")
				return
			end

			-- A peer can write to a borrowed EditableImage without changing
			-- its Content. Only a decoded URI is stable across commands.
			if job.source.SourceType == Enum.ContentSourceType.Uri then
				cache = data
			end

			local dst = scratch or buffer.create(buffer.len(data.source))
			scratch = dst
			local mask = wanted

			job.reread = false
			if convert(job, data.source, dst, mask) then
				publish(job, data, dst, mask)
				return
			end
		end
	end

	local function setMask(mask: number): boolean
		if closed or not Pixels.valid(mask) then
			return false
		end

		if mask == ORIGINAL then
			clear()
			changed(message(), wanted)
			return true
		end

		local good, now, source, ready = pcall(current)
		if not good or not now or not source or not ready then
			return false
		end

		if key ~= now then
			clear()
		end

		if wanted == mask then
			return true
		end

		if mask == 0 then
			local knownUnreadable = unreadableSource
			clear()
			hideOriginals()
			wanted, shown, key, mode, unreadableSource = 0, 0, now, "none", knownUnreadable
			changed(message(), wanted)

			return true
		end

		wanted, key, issue, note = mask, now, nil, nil

		if unreadableSource == source and not pending and canFallbackUri(source) then
			applyFallback(source, mask)
			return true
		end

		if pending and cache and shown == mask then
			-- A stable URI is already on screen. Discard the unfinished
			-- conversion without touching the displayed image or its cache.
			pending = nil
		elseif pending then
			-- Also covers a burst which ends on the mask already converting.
			pending.reread = source.SourceType == Enum.ContentSourceType.Object
		else
			local job: Job = { key = now, source = source }
			pending = job

			task.defer(function()
				local ok = pcall(run, job)
				if not ok then
					fail(job, "Channel preview failed. Showing the original.")
				end
			end)
		end

		changed(message(), wanted)
		return true
	end

	return {
		setMask = setMask,

		isolate = function(bit: number): boolean
			return Pixels.single(bit) and setMask(if wanted == bit then ORIGINAL else bit)
		end,

		toggle = function(bit: number): boolean
			return Pixels.single(bit) and setMask(bit32.bxor(wanted, bit))
		end,

		reset = function()
			return setMask(ORIGINAL)
		end,

		refresh = function()
			local mask = wanted
			clear()
			return setMask(mask)
		end,

		invalidate = invalidate,

		close = function()
			closed = true
			clear()
		end,

		message = message,

		state = function()
			return {
				requested = wanted,
				displayed = shown,
				pending = pending ~= nil,
				error = issue,
				note = note,
				mode = mode,
				closed = closed,
				opening = opening,
				bytes = (if cache then buffer.len(cache.source) else 0)
					+ (if scratch then buffer.len(scratch) else 0),
			}
		end,
	}
end

return table.freeze(Channels)
