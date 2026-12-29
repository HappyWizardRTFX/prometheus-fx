--!strict
-- What View.new returns.

local PageContext = require(script.Parent.PageContext)

local Interface = {}

-- Collects the returned table.
function Interface.create(page: PageContext.Context)
	local root = page.root
	local controls = page.controls
	local settle = page.settle
	local closePopovers = page.closePopovers
	local openGameCode = page.openGameCode

	controls.play, controls.stop, controls.live =
		page.header.buttons.emit, page.header.buttons.stop, page.header.buttons.replay
	controls.placeCopy, controls.install, controls.code =
		page.outside.button, page.popup.install, page.popup.code
	controls.autoPlay, controls.status, controls.native =
		page.popup.radios.Automatically, page.status, page.rateWarning.button
	controls.onFinish, controls.effectLength = page.footer.whenDone, page.footer.effect

	return {
		root = root,
		body = page.body,
		scroll = page.scroll,
		header = page.header,
		popover = page.popup,
		inGame = page.gameRow,
		gameActions = page.gameActions,
		prepareCommands = page.mountLayout,
		timeline = page.timeline,
		footer = page.footer,
		controls = controls,
		fields = page.fields,
		render = page.render,
		settle = settle,
		play = page.play,

		tickTimer = function(_dt: number)
			if root.Visible then
				page.paintTimer()
			end
		end,

		getRenderCount = function()
			return page.renderCount
		end,

		getLayoutName = function()
			return page.currentLayout
		end,

		getLayout = function()
			return page.layout
		end,

		typing = function()
			return page.popup.typing() or (page.layout and page.layout.typing()) or page.footer.typing()
		end,

		cancelDrafts = function()
			if page.layout then
				page.layout.cancel()
			end

			page.footer.cancel()
		end,

		openGameCode = openGameCode,

		showCode = function(open: boolean)
			if open then
				if settle() then
					openGameCode()
				end
			else
				page.popup.close()
			end
		end,

		showReview = function()
			if page.oneTarget() and settle() then
				page.popup.open(true)
			end
		end,

		closePopovers = closePopovers,

		key = function(key: string): boolean
			if key == "Escape" and page.popup.frame.Visible then
				if page.popup.typing() then
					page.popup.releaseFocus()
				else
					closePopovers()
				end

				return true
			end

			return false
		end,
	}
end

return Interface
