--!strict
local Styles = {}

export type Style = {
	id: string,
	canvas: Color3,
	grid: Color3,
	curve: Color3,
	selected: Color3,
	point: Color3,
	axisTime: Color3,
	axisValue: Color3,
	continuation: Color3,
	continuationEnvelope: Color3,
	envelopeHandle: Color3,
	envelope: Color3,
	thickness: number,
	radius: number,
	classic: boolean?,
	gridStyle: string?,
	filledEnvelope: boolean?,
	envelopeFillColor: Color3?,
	outline: Color3?,
	outlineThickness: number?,
	selectedBorder: Color3?,
	envelopeCenter: Color3?,
}

local graphs = require(script.Parent.ThemeTokens).graphs

Styles.A, Styles.Contrast, Styles.Light, Styles.Graphite =
	graphs.A :: Style, graphs.Contrast :: Style, graphs.Light :: Style, graphs.Graphite :: Style

function Styles.get(name: string, mode: string?, step: string?, accent: string?): Style
	local style = if name == "Contrast"
		then Styles.Contrast
		else if name == "Light"
			then Styles.Light
			else if name == "Graphite" then Styles.Graphite else Styles.A

	if mode == "Studio" and accent == "Studio" then
		local data = require(script.Parent.StudioGraphMasterData) :: any

		local classic: any = table.clone(style)

		for role, bytes in data.colors do
			classic[role] = require(script.Parent.Parent.editor.ColorMath).fromRGBBytes(bytes)
		end

		classic.classic, classic.thickness, classic.outlineThickness =
			true, data.curve.coreWidth, data.curve.outlineWidth
		classic.continuation, classic.continuationEnvelope = classic.curve, classic.envelope

		return classic
	end

	if mode == "Light" then
		local lightStyle = require(script.Parent.LightPalette).graph(step) :: Style

		lightStyle.thickness, lightStyle.radius = style.thickness, style.radius
		return lightStyle
	end

	if name == "Light" then
		local lightStyle = require(script.Parent.LightPalette).graph(step) :: Style

		return lightStyle
	end

	return table.clone(style)
end

function Styles.initial(): string
	return "A"
end

return Styles
