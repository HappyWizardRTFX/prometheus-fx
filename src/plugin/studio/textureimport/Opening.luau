--!strict
-- Opens files from this computer.
local Http = game:GetService("HttpService")
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Gallery = require(script.Parent.Parent.TextureGalleryStorage)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Opening = {}

local function describeSkipped(skipped: { Context.SkippedFile }): string?
	local first = skipped[1]
	if not first then
		return nil
	end

	if #skipped == 1 then
		return string.format('Skipped "%s". %s', first.name, first.reason)
	end

	return string.format('Skipped %d files, starting with "%s". %s', #skipped, first.name, first.reason)
end

-- Creates importFiles.
function Opening.create(images: Context.Context)
	local storage = images.storage
	local ports = images.ports
	local pending = images.pending
	local notify = images.notify
	local release = images.release
	local live = images.live

	local function importFiles(): boolean
		if images.closed or not images.active or images.busy or images.restoring then
			return false
		end

		images.busy = true
		local token = images.generation
		images.status = "Choose PNG or JPG files..."
		notify()

		task.spawn(function()
			while images.loading and not images.closed do
				task.wait()
			end

			if images.closed then
				return
			end

			local ok, response = pcall(ports.prompt)
			if ok and type(response) == "table" then
				for _, file in response do
					pending[file] = true
				end

				local savedEntries = table.clone(images.refresh(true) or {})
				local queue: { { file: any, name: string, bytes: number } } = {}
				local reservedCount, reservedBytes = #images.entries, images.bytes

				local skipped: { Context.SkippedFile } = {}
				local function skip(file: any, name: any, reason: string)
					table.insert(
						skipped,
						{ name = if type(name) == "string" then name else "Unnamed file", reason = reason }
					)

					release(file)
				end

				for _, file in response do
					local readable, name, size = pcall(function()
						return file.Name, file.Size
					end)

					local extension = if readable and type(name) == "string"
						then string.lower(string.match(name, "%.([^%.]+)$") or "")
						else ""

					if images.closed then
						release(file)
					elseif
						not readable or (extension ~= "png" and extension ~= "jpg" and extension ~= "jpeg")
					then
						skip(file, readable and name, "Unsupported file. Choose PNG or JPG.")
					elseif
						type(size) ~= "number"
						or size ~= size
						or size <= 0
						or size > Helpers.Import.maximumBytes
					then
						skip(file, name, "File is empty, unreadable, or exceeds 64 MiB.")
					elseif
						reservedCount >= Helpers.Import.maximumEntries
						or reservedBytes + size > Helpers.Import.maximumBytes
					then
						skip(
							file,
							name,
							"From Disk holds up to 16 files or 64 MiB. Remove an image to make room."
						)
					else
						reservedCount += 1
						reservedBytes += size
						table.insert(queue, { file = file, name = name, bytes = size })
					end
				end

				local imported: { Context.Entry } = {}
				local captured: { [Context.Entry]: Gallery.Record } = {}
				local warning: string? = nil

				for _, candidate in queue do
					local file = candidate.file

					if images.closed then
						release(file)
						continue
					end

					local decoded: any = nil
					local valid, failure = pcall(function()
						local uri = file:GetTemporaryId()
						assert(
							type(uri) == "string" and string.sub(uri, 1, 10) == "rbxtemp://",
							"File returned no temporary image address"
						)

						decoded = ports.decode(uri)
						assert(
							decoded
								and typeof(decoded.Size) == "Vector2"
								and decoded.Size.X > 0
								and decoded.Size.Y > 0,
							"Image could not be decoded"
						)

						if not images.closed then
							local id = Http:GenerateGUID(false)
							local entry: Context.Entry = {
								id = id,
								name = candidate.name,
								bytes = candidate.bytes,
								uri = uri,
								file = file,
								size = decoded.Size,
							}
							table.insert(imported, entry)

							if storage then
								local packed, record =
									pcall(Gallery.capture, id, candidate.name, candidate.bytes, decoded)
								if packed and record and Gallery.canSave(savedEntries, record) then
									captured[entry] = record
									table.insert(savedEntries, record)
								end
							end
						end
					end)

					Helpers.destroy(decoded)

					if not valid or images.closed then
						skip(file, candidate.name, "Could not open image: " .. ErrorText.clean(failure))
					end
				end

				if #imported > 0 and not images.closed then
					local written: { [Context.Entry]: Gallery.SavedMetadata } = {}
					local saved = false

					if next(captured) then
						saved = images.updateGallery(function(records)
							for _, entry in imported do
								local record = captured[entry]
								if record and Gallery.canSave(records, record) then
									table.insert(records, record)
									written[entry] = Gallery.savedMetadata(record)
								end
							end

							return true, nil
						end)
					end

					if not images.closed then
						local sessionOnly = 0

						for _, entry in imported do
							entry.saved = if saved then written[entry] else nil
							if storage and not entry.saved then
								sessionOnly += 1
							end

							table.insert(images.entries, entry)
							images.bytes += entry.bytes
							pending[entry.file] = nil
						end

						images.galleryRevision += 1

						if live(token) then
							images.selected = imported[#imported].id
						end

						if sessionOnly > 0 then
							warning = if sessionOnly == 1
								then "One image opened for this session only."
								else string.format(
									"%d images opened for this session only.",
									sessionOnly
								)
						end
					end
				end

				if live(token) then
					local summary: { string } = {}

					if #imported > 0 then
						table.insert(
							summary,
							string.format(
								"Added %d image%s to From Disk.",
								#imported,
								if #imported == 1 then "" else "s"
							)
						)
					end

					for _, note in { describeSkipped(skipped) or "", warning or "" } do
						if note ~= "" then
							table.insert(summary, note)
						end
					end

					images.status = if #summary > 0 then table.concat(summary, " ") else "Import cancelled."
				end
			elseif live(token) then
				images.status = if ok
					then "Import cancelled."
					else "File import failed: " .. ErrorText.clean(response)
			end

			images.busy = false
			images.resumeRefresh()
			notify()
		end)

		return true
	end
	images.importFiles = importFiles
end

return Opening
