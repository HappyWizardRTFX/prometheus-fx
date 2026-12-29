--!strict
-- Plays and stops the effect from the header.
local Context = require(script.Parent.Parent.EmitterContext)
local PageContext = require(script.Parent.PageContext)

local Playing = {}

-- Creates the functions behind the header.
function Playing.create(page: PageContext.Context)
	local input = page.input
	local binding = page.binding
	local options = page.options

	local function overlayChanged()
		page.generation += 1

		if page.header and page.popup then
			page.header.paintGameCode(page.popup.frame.Visible)
		end
	end
	page.overlayChanged = overlayChanged

	local function context()
		return Context.read(binding, "emitter")
	end
	page.context = context

	local function settle(): boolean
		if input.wheel then
			input.wheel.finish(false)
		end

		if page.layout and not page.layout.settle() then
			return false
		end

		if page.footer and not page.footer.settle() then
			return false
		end

		input:finish(false)
		return binding:finish(false)
	end
	page.settle = settle

	local function changed()
		if options.requestRender then
			options.requestRender()
		elseif page.render then
			page.render()
		end
	end
	page.changed = changed

	local function closePopovers()
		if page.popup then
			page.popup.close()
		end
	end
	page.closePopovers = closePopovers

	local function grouped(): boolean
		return options.grouped ~= nil and options.grouped()
	end
	page.grouped = grouped

	local function oneTarget(): boolean
		if grouped() then
			binding.message = "Select one emitter"
			changed()
			return false
		end

		return true
	end
	page.oneTarget = oneTarget

	local function openGameCode(): boolean
		if not oneTarget() or not binding.target or not page.root.Visible then
			return false
		end

		if not page.popup.frame.Visible then
			page.popup.open(false)
		end

		return page.popup.frame.Visible
	end
	page.openGameCode = openGameCode

	local function preview(): (boolean, string?)
		if options.canPreview then
			return options.canPreview()
		end

		return false, nil
	end
	page.preview = preview

	local function canPlay(): boolean
		local e, config = binding.target, binding.config
		if options.canPreview and (grouped() or (e and not binding.controlled)) then
			return (preview())
		end

		return e ~= nil
			and e:IsDescendantOf(workspace)
			and (binding.controlled or grouped())
			and not binding.readOnly
			and config ~= nil
			and (config.stream ~= nil or #config.bursts > 0)
	end

	local function play(group: boolean)
		if not settle() then
			return
		end

		if canPlay() then
			options.play(group)
		else
			binding.message = if binding.target and not binding.target:IsDescendantOf(workspace)
				then "Place a copy in Workspace to preview this effect."
				else if not binding.controlled
					then select(2, preview()) or "This stream uses Roblox Enabled and Rate."
					else "Add a stream or a burst first"
			binding:emit()
		end

		changed()
	end
	page.play = play
end

return Playing
