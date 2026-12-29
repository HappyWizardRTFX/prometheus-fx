--!strict
local LightPalette = require(script.Parent.LightPalette)

local lightRoles = LightPalette.roles("Soft")
local light = table.freeze({
	background = lightRoles.MainBackground,
	panel = lightRoles.Titlebar,
	field = lightRoles.InputFieldBackground,
	border = lightRoles.Border,
	text = lightRoles.MainText,
	secondary = lightRoles.SubText,
	accent = lightRoles.accent,
	selection = lightRoles.selection,
	curve = lightRoles.curve,
	key = lightRoles.key,
	burst = lightRoles.burst,
})

local dark = table.freeze({
	background = Color3.fromRGB(15, 18, 24),
	panel = Color3.fromRGB(24, 29, 38),
	canvas = Color3.fromRGB(30, 36, 46),
	border = Color3.fromRGB(72, 84, 102),
	text = Color3.fromRGB(235, 239, 244),
	muted = Color3.fromRGB(166, 178, 194),
	dim = Color3.fromRGB(121, 133, 149),
	accent = Color3.fromRGB(92, 196, 175),
	curve = Color3.fromRGB(255, 153, 102),
	point = Color3.fromRGB(255, 213, 79),
	grid = Color3.fromRGB(56, 65, 80),
	blue = Color3.fromRGB(105, 208, 255),
	button = Color3.fromHex("29313E"),
	replay = Color3.fromHex("234146"),
	onBurst = Color3.fromHex("1B1206"),
	groupSegment = Color3.fromHex("181C24"),
	groupHover = Color3.fromHex("1A1F28"),
	groupFields = Color3.fromHex("141820"),
	tag = Color3.fromHex("2A2F3A"),
	liveStop = Color3.fromHex("3A4250"),
	groupSecondary = Color3.fromHex("9AA2B1"),
	groupCaption = Color3.fromHex("AAB2C0"),
	warningText = Color3.fromHex("E8A0A0"),
	activeNumber = Color3.fromHex("583422"),
	checkerLight = Color3.fromHex("41444B"),
	checkerDark = Color3.fromHex("2A2D33"),
	textureNotice = Color3.fromHex("1A1712"),
	noticeText = Color3.fromHex("C8B49A"),
	textureButton = Color3.fromHex("252A3D"),
	onAccent = Color3.fromHex("0D1A17"),
	textureStroke = Color3.fromHex("4A5363"),
	textureOk = Color3.fromHex("7FE0C4"),
	textureSelection = Color3.fromHex("1D3530"),
	textureWell = Color3.fromHex("14171C"),
	limit = Color3.fromHex("FF5CAA"),
	white = Color3.fromHex("FFFFFF"),
	black = Color3.fromHex("000000"),
})

local graphs = {}
graphs.A = {
	id = "A",
	canvas = Color3.fromRGB(30, 36, 46),
	grid = Color3.fromRGB(56, 65, 80),
	curve = Color3.fromRGB(255, 153, 102),
	selected = Color3.fromRGB(105, 208, 255),
	point = Color3.fromRGB(255, 213, 79),
	axisTime = Color3.fromRGB(105, 208, 255),
	axisValue = Color3.fromRGB(255, 190, 92),
	continuation = Color3.fromRGB(143, 111, 96),
	continuationEnvelope = Color3.fromRGB(86, 110, 100),
	envelopeHandle = Color3.fromRGB(92, 196, 175),
	envelope = Color3.fromRGB(126, 167, 145),
	thickness = 2,
	radius = 5,
}

graphs.Contrast = {
	id = "Contrast",
	canvas = Color3.fromRGB(12, 18, 26),
	grid = Color3.fromRGB(64, 79, 92),
	curve = Color3.fromRGB(255, 190, 92),
	selected = Color3.fromRGB(125, 220, 255),
	point = Color3.fromRGB(255, 222, 100),
	axisTime = Color3.fromRGB(125, 220, 255),
	axisValue = Color3.fromRGB(255, 190, 92),
	continuation = Color3.fromRGB(165, 139, 111),
	continuationEnvelope = Color3.fromRGB(101, 130, 117),
	envelopeHandle = Color3.fromRGB(125, 240, 220),
	envelope = Color3.fromRGB(155, 190, 170),
	thickness = 3,
	radius = 6,
}

graphs.Light = LightPalette.graph("Soft")

graphs.Graphite = {
	id = "Graphite",
	canvas = Color3.fromHex("28282A"),
	grid = Color3.fromHex("3E3E42"),
	curve = Color3.fromHex("EBEBEB"),
	point = Color3.fromHex("FFC83C"),
	selected = Color3.fromHex("7FCFFF"),
	axisTime = Color3.fromHex("B6D9EC"),
	axisValue = Color3.fromHex("D6CBAC"),
	continuation = Color3.fromHex("929296"),
	continuationEnvelope = Color3.fromHex("718A7F"),
	envelopeHandle = Color3.fromHex("90DDBB"),
	envelope = Color3.fromHex("8DAF9F"),
	thickness = 2,
	radius = 5,
}

return table.freeze({
	-- P469: channel identity must remain independent of the chosen Highlight.
	textureChannels = table.freeze({
		R = Color3.fromHex("FF969B"),
		G = Color3.fromHex("83E5AC"),
		B = Color3.fromHex("87B9FF"),
		A = Color3.fromHex("F0F3F9"),
	}),
	-- P498 item 9: multiply tints for colour-channel previews of unreadable images,
	-- indexed by the R=1, G=2, B=4 mask bits.
	channelTint = table.freeze({
		[1] = Color3.new(1, 0, 0),
		[2] = Color3.new(0, 1, 0),
		[3] = Color3.new(1, 1, 0),
		[4] = Color3.new(0, 0, 1),
		[5] = Color3.new(1, 0, 1),
		[6] = Color3.new(0, 1, 1),
		[7] = Color3.new(1, 1, 1),
	}),
	-- Backing colour for inverted-alpha fallback on unreadable URI textures.
	channelAlphaBacking = dark.white,
	quickFavorites = table.freeze({
		surface = Color3.fromHex("141920"),
		border = Color3.fromHex("343B49"),
		rowHover = Color3.fromHex("2C3442"),
		title = Color3.fromHex("8B95A7"),
		text = Color3.fromHex("E8ECF2"),
		reason = Color3.fromHex("7F8796"),
		outline = Color3.fromHex("6C7688"),
		star = Color3.fromHex("C9D1DD"),
	}),
	actionNotice = table.freeze({
		appliedFill = Color3.fromHex("1D3B35"),
		appliedText = Color3.fromHex("BFF3E6"),
		quietFill = Color3.fromHex("2A313D"),
		quietText = Color3.fromHex("C9D2DE"),
		hideStroke = Color3.fromHex("FF6B81"),
	}),
	dark = dark,
	graphs = table.freeze(graphs),
	light = light,
	lightRoles = table.freeze(lightRoles),
})
