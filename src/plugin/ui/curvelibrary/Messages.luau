--!strict
-- Shows a message and offers Undo.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Draft = require(script.Parent.Parent.TextDraft)
local Input = require(script.Parent.Parent.InputAdapter)
local Context = require(script.Parent.Context)

local Messages = {}

-- Creates the functions that close the menu.
function Messages.createMenuClosing(library: Context.Context)
	local input = library.input
	local scope = library.scope
	local shield = library.shield
	local ghost = library.ghost

	local function current(old: Draft.Context?): boolean
		local actual = library.ports.context()

		return not library.closed
			and not scope.destroyed
			and old ~= nil
			and actual ~= nil
			and old.owner == actual.owner
			and old.epoch == actual.epoch
			and old.revision == actual.revision
			and old.keyId == actual.keyId
			and not (old.owner and old.owner.closed)
	end
	library.current = current

	local function closeMenu()
		if shield.Visible then
			library.menuGeneration += 1
		end

		shield.Visible, library.menuContext, library.menuAction = false, nil, nil
	end
	library.closeMenu = closeMenu

	local function dismissMenu(event: InputObject): boolean
		if not shield.Visible or not Input.isPress(event.UserInputType) or input:inside(library.menu) then
			return false
		end

		if input:claimPress(event) then
			input:blockPress(event)
			closeMenu()
		end

		return true
	end
	library.dismissMenu = dismissMenu

	scope:track(shield.InputBegan:Connect(dismissMenu))

	local function clearGhost()
		ghost.Visible, library.marker.Visible = false, false
		for _, child in ghost:GetChildren() do
			child:Destroy()
		end
	end
	library.clearGhost = clearGhost
end

-- Creates the message with Undo.
function Messages.create(library: Context.Context)
	local view = library.view
	local input = library.input
	local scope = library.scope
	local toast = library.toast
	local toastText = library.toastText
	local undoButton = library.undoButton

	library.collapseTask = nil
	local function clearUndo(immediate: boolean?)
		if library.undoTask then
			pcall(task.cancel, library.undoTask)
			library.undoTask = nil
		end

		library.undoBefore, library.undoExpected, toast.Visible = nil, nil, false
		library.sharedUndo = nil

		if immediate then
			if library.collapseTask then
				pcall(task.cancel, library.collapseTask)
				library.collapseTask = nil
			end

			view.root:SetAttribute("CurveNotice", false)
		elseif not library.collapseTask then
			-- Hide now, but keep the graph geometry stable for the dismissing
			-- press and its capture, regardless of handler delivery order.
			library.collapseTask = task.defer(function()
				repeat
					game:GetService("RunService").Heartbeat:Wait()
				until library.closed or scope.destroyed or not input.active

				library.collapseTask = nil

				if not library.closed and not scope.destroyed and not toast.Visible then
					view.root:SetAttribute("CurveNotice", false)
				end
			end)
		end
	end
	library.clearUndo = clearUndo

	local function placeToast()
		local available = math.max(0, PanelScale.logicalSize(view.root).X - 20)
		local textWidth =
			game:GetService("TextService")
				:GetTextSize(toastText.Text, toastText.TextSize, toastText.Font, Vector2.new(10000, 24)).X
		local width = math.min(available, math.ceil(textWidth) + 70)
		local labelWidth = math.max(0, width - 68)

		toast.Size = UDim2.fromOffset(width, 24)
		toastText.Position, toastText.Size = UDim2.fromOffset(8, 0), UDim2.fromOffset(labelWidth, 24)
		undoButton.Position = UDim2.fromOffset(16 + labelWidth, 3)
	end
	library.placeToast = placeToast

	local function activity(event: InputObject)
		if
			toast.Visible
			and not (event.UserInputType == Enum.UserInputType.MouseButton1 and input:inside(undoButton))
		then
			clearUndo()
		end
	end
	library.activity = activity
end

return Messages
