--!strict
-- Types a number inside the menu.
local Gui = require(script.Parent.Parent.Gui)
local Numeric = require(script.Parent.Parent.NumericControl)
local Arithmetic = require(script.Parent.Parent.Parent.editor.Arithmetic)
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local NumberField = {}

-- Creates editNumber.
function NumberField.create(quick: Context.Context)
	local choices = quick.choices
	local clearChoices = quick.clearChoices

	local function editNumber(editor: Registry.NumberEdit, point: Vector2, title: string, layout: string?)
		clearChoices()
		quick.place(choices, point, math.max(224, Helpers.textWidth(title, 13) + 22), 110)
		choices.title.Text = title
		choices.root.Visible = true
		local depth = choices.root.ZIndex + 2
		local content = Gui.frame(choices.root, {
			Name = "NumberEditor",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = depth,
		})
		quick.choiceScope:own(content)

		Gui.label(content, {
			Text = editor.detail,
			TextSize = 11,
			Position = UDim2.fromOffset(10, 32),
			Size = UDim2.new(1, -20, 0, 18),
			ZIndex = depth,
		})

		local box = Gui.textbox(content, {
			Name = "NumberValue",
			Text = string.format("%.9g", editor.value),
			Position = UDim2.fromOffset(10, 52),
			Size = UDim2.new(1, -82, 0, 24),
			ZIndex = depth,
		})

		local apply = Gui.button(content, "Apply", {
			Position = UDim2.new(1, -66, 0, 52),
			Size = UDim2.fromOffset(56, 24),
			TextSize = 11,
			ZIndex = depth,
		})

		local notice = Gui.label(content, {
			Name = "Problem",
			Text = "",
			TextSize = 10,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			Position = UDim2.fromOffset(10, 80),
			Size = UDim2.new(1, -20, 0, 28),
			Visible = false,
			ZIndex = depth,
		})

		local form: { submit: (boolean?) -> (), box: TextBox }
		local submittedText: string? = nil

		local function applyValue()
			if quick.numberEdit ~= form or quick.applying then
				return
			end

			local value, errorText = Arithmetic.evaluate(box.Text, editor.value)
			if not value or value ~= value or math.abs(value) == math.huge then
				notice.Text, notice.Visible = errorText or "Enter a number.", true
				return
			end

			quick.applying = true
			local called, ok, problem = pcall(editor.apply, value, layout)
			quick.applying = false

			if quick.numberEdit ~= form then
				return
			end

			if called and ok then
				clearChoices()
				quick.observed = nil
				quick.redraw()
			else
				notice.Text, notice.Visible = problem or "The value could not be changed.", true
			end
		end

		form = {
			box = box,

			submit = function(explicit)
				local text = box.Text

				-- A queued FocusLost can repeat the keyboard submit. A later
				-- explicit Enter must still be able to retry a refused value.
				if explicit or submittedText ~= text then
					submittedText = text
					applyValue()
				end
			end,
		}

		quick.numberEdit = form

		quick.choiceScope:track(apply.Activated:Connect(function()
			form.submit(true)
		end))

		quick.choiceScope:track(box.FocusLost:Connect(function(enter)
			if enter then
				task.defer(form.submit)
			end
		end))

		Numeric.selectAll(box, function()
			return quick.numberEdit == form
		end)
	end
	quick.editNumber = editNumber
end

return NumberField
