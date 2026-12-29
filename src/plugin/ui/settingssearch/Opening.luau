--!strict
-- Opens, places and closes the search.
local Gui = require(script.Parent.Parent.Gui)
local Context = require(script.Parent.Context)

local Opening = {}

-- Creates the functions that open and close.
function Opening.create(search: Context.Context)
	local port = search.port
	local box = search.box
	local subBar = search.subBar
	local results = search.results

	local function place(y: number, height: number, light: boolean)
		search.pageY, search.pageHeight, search.lightPage = y, height, light
		subBar.Position = UDim2.fromOffset(10, y)
		subBar.Size = UDim2.new(1, -20, 0, 18)
		results.Position = UDim2.fromOffset(8, y + 22)
		results.Size = UDim2.new(1, -16, 0, math.max(0, height - 22))
		Gui.paint(results, "BackgroundColor3", Gui.tint("background", Gui.colors.background))

		results.BackgroundTransparency = if light then 0 else 1
		search.placeDots(search.lastCounts)
	end
	search.place = place

	local function selectAll()
		box:CaptureFocus()
		task.defer(function()
			if search.active and box:IsFocused() then
				box.CursorPosition = #box.Text + 1
				box.SelectionStart = 1
			end
		end)
	end

	local function setVisible(on: boolean)
		search.header.Visible, subBar.Visible, results.Visible, search.overlay.Visible = on, on, on, on
		port.windowTitle.Visible = not on
		port.controls.setSearching(on)

		if not on then
			search.footnote.Visible = false

			for _, dot in search.dots do
				dot.Visible = false
			end
		end
	end

	local function activate(): boolean
		if search.active then
			selectAll()
			return true
		end

		if not search.frame.Visible or port.busy() or not port.prepare() then
			return false
		end

		search.active = true
		box.Text = ""
		results.CanvasPosition = Vector2.zero
		setVisible(true)
		port.render()
		box:CaptureFocus()

		return true
	end
	search.activate = activate

	-- Hides search without changing the page; the previous tab and its scroll
	-- position were never touched, so they come back exactly as they were.
	local function deactivate(): boolean
		if not search.active then
			return false
		end

		search.active = false

		if box:IsFocused() then
			box:ReleaseFocus(false)
		end

		box.Text = ""
		setVisible(false)
		return true
	end
	search.deactivate = deactivate

	local function close(): boolean
		if not deactivate() then
			return false
		end

		port.render()
		return true
	end
	search.close = close
end

return Opening
