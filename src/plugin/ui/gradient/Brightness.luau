--!strict
-- Changes how bright a stop is by dragging.
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local WheelSteps = require(script.Parent.Parent.WheelSteps)
local ColorMath = require(script.Parent.Parent.Parent.editor.ColorMath)
local Chroma = require(script.Parent.Parent.Parent.editor.ColorChroma)
local NumberFormat = require(script.Parent.Parent.Parent.editor.NumberFormat)
local Context = require(script.Parent.Context)

local Brightness = {}

-- Creates the gesture.
function Brightness.create(editor: Context.Context)
	local input = editor.input
	local active = editor.active

	editor.previousId = nil

	local function brightness(target: GuiObject, marker: TextButton?)
		if not input.wheel then
			return
		end

		local owner: Session.Session? = nil
		local token: string? = nil
		local keyId: string? = nil
		local epoch = 0
		local h, saturation, initial = 0, 0, 0

		local function color(): Color3?
			local s, k = active()
			if
				not s
				or not k
				or editor.picker.frame.Visible
				or (marker and marker:GetAttribute("KeyId") ~= k.id)
			then
				return nil
			end

			local p = Gradient.at(s.document.source, table.find(s.document.source.channels.r.keys, k) or 1)
			return Color3.new(p.r, p.g, p.b)
		end

		local function owns(): boolean
			local s, k = active()

			return s ~= nil
				and k ~= nil
				and s == owner
				and s.epoch == epoch
				and k.id == keyId
				and s.operation ~= nil
				and s.operation.token == token
		end

		input.wheel.attach({ target }, {
			visual = if marker then marker:FindFirstChild("Visual") :: GuiObject? else nil,
			hoverColor = editor.fieldStrokeColor,
			focusTarget = if marker then nil else editor.hex,

			steps = function()
				return WheelSteps.get("Lightness")
			end,

			prepare = function()
				return editor.commitFields() and color() ~= nil
			end,

			read = function()
				local c = color()
				if not c then
					return nil
				end

				local _, _, l = ColorMath.toHSL(c)
				return l
			end,

			clamp = function(n)
				return math.clamp(n, 0, 1)
			end,

			begin = function()
				local session, k = active()
				local c = color()
				if not session or not k or not c then
					return false
				end

				if session.ending then
					session:settle()
				end

				if not session:begin() then
					return false
				end

				owner, keyId, epoch, token =
					session, k.id, session.epoch, if session.operation then session.operation.token else nil

				h, saturation, initial = Chroma.resolve(k.id, c, session.document.id)
				return token ~= nil
			end,

			valid = owns,

			change = function(n)
				if not owns() or not owner or not keyId then
					return false
				end

				local c = ColorMath.fromHSL(h, saturation, n)
				return owner:command({ kind = "Edit", keyId = keyId, color = { r = c.R, g = c.G, b = c.B } })
			end,

			finish = function(cancel)
				if owner and owner.operation and owner.operation.token == token then
					if cancel then
						owner:cancel()
					else
						owner:commit()
					end
				end

				owner = nil
			end,

			format = function(n)
				local delta = (n - initial) * 100
				return "Brightness " .. (if delta >= 0 then "+" else "") .. NumberFormat.display(delta) .. "%"
			end,
		}, editor.scope)
	end
	editor.brightness = brightness

	brightness(editor.swatch, nil)
end

return Brightness
