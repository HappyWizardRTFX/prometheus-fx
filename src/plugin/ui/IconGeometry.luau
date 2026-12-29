--!strict
-- Verbatim approved Claude QF section 4, authoring space 24x24.
export type Primitive =
	{ kind: string, pts: { { number } }?, args: { number }?, closed: boolean?, w: number? }

local Geometry: { [string]: { Primitive } } = {
	Auto = {
		{
			kind = "path",
			pts = { { 3, 18, 0, 0, 3.5, 0 }, { 12, 7, -4.5, 0, 4.5, 0 }, { 21, 18, -3.5, 0 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 6.5, 7 }, { 17.5, 7 } },
			closed = false,
			w = 1.5,
		},
		{
			kind = "dot",
			args = { 6.5, 7, 1.7 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 17.5, 7, 1.7 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 7, 2.8 },
			w = 2,
		},
	},
	Linear = {
		{
			kind = "path",
			pts = { { 3.5, 19 }, { 20.5, 5 } },
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 12, 2.8 },
			w = 2,
		},
	},
	Constant = {
		{
			kind = "path",
			pts = { { 3, 17.5 }, { 12, 17.5 }, { 12, 6.5 }, { 21, 6.5 } },
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 6.5, 2.8 },
			w = 2,
		},
	},
	Break = {
		{
			kind = "path",
			pts = {
				{ 3, 18, 0, 0, 4.667, -1.333 },
				{ 12, 6.5, -1.333, 6.333, 1.333, 6.333 },
				{ 21, 18, -4.667, -1.333 },
			},
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 6.5, 2.8 },
			w = 2,
		},
	},
	Weighted = {
		{
			kind = "path",
			pts = { { 3, 18, 0, 0, 3.5, 0 }, { 12, 7, -4.5, 0, 4.5, 0 }, { 21, 18, -3.5, 0 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 8.5, 7 }, { 17.8, 7 } },
			closed = false,
			w = 1.5,
		},
		{
			kind = "path",
			pts = { { 17.8, 5.2 }, { 21.4, 5.2 }, { 21.4, 8.8 }, { 17.8, 8.8 } },
			closed = true,
			w = 1.5,
		},
		{
			kind = "dot",
			args = { 8.5, 7, 1.7 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 7, 2.8 },
			w = 2,
		},
	},
	CurveTab = {
		{
			kind = "path",
			pts = { { 3, 19, 0, 0, 7, 0 }, { 21, 5, -10, 0 } },
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 10.9, 12, 2.8 },
			w = 2,
		},
	},
	ThemeTab = {
		{
			kind = "circle",
			args = { 12, 12, 8 },
			w = 2,
		},
		{
			kind = "fill",
			pts = {
				{ 12, 20 },
				{ 9.93, 19.73 },
				{ 8, 18.93 },
				{ 6.34, 17.66 },
				{ 5.07, 16 },
				{ 4.27, 14.07 },
				{ 4, 12 },
				{ 4.27, 9.93 },
				{ 5.07, 8 },
				{ 6.34, 6.34 },
				{ 8, 5.07 },
				{ 9.93, 4.27 },
				{ 12, 4 },
			},
		},
	},
	ColorTab = {
		{
			kind = "rrect",
			args = { 3, 8, 18, 8, 2 },
			w = 2,
		},
		{
			kind = "path",
			pts = { { 9, 5 }, { 9, 19 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 15, 5 }, { 15, 19 } },
			closed = false,
			w = 2,
		},
	},
	Panel = {
		{
			kind = "rrect",
			args = { 3, 4.5, 18, 15, 2 },
			w = 2,
		},
		{
			kind = "path",
			pts = { { 3, 9.5 }, { 21, 9.5 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 8.5, 9.5 }, { 8.5, 19.5 } },
			closed = false,
			w = 2,
		},
	},
	Keys = {
		{
			kind = "rrect",
			args = { 2.5, 6, 19, 12, 2 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 7, 10.5, 1 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 10.5, 1 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 17, 10.5, 1 },
			w = 2,
		},
		{
			kind = "path",
			pts = { { 8, 14.5 }, { 16, 14.5 } },
			closed = false,
			w = 2,
		},
	},
	EmitterTab = {
		{
			kind = "path",
			pts = { { 8.5, 20.5 }, { 15.5, 20.5 }, { 14, 16.5 }, { 10, 16.5 } },
			closed = true,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 10.4, 13.8 }, { 8.6, 10.8 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 13.6, 13.8 }, { 15.4, 10.8 } },
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 7.2, 7.6, 1.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 5, 1.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 16.8, 7.6, 1.6 },
			w = 2,
		},
	},
	Emit = {
		{
			kind = "fill",
			pts = { { 4.5, 5.4 }, { 15.2, 12 }, { 4.5, 18.6 } },
		},
		{
			kind = "path",
			pts = { { 4.5, 5.4 }, { 15.2, 12 }, { 4.5, 18.6 } },
			closed = true,
			w = 1.5,
		},
		{
			kind = "dot",
			args = { 18.6, 7.6, 1.5 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 20.6, 12, 1.7 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 18.6, 16.4, 1.5 },
			w = 2,
		},
	},
	Repeat = {
		{
			kind = "path",
			pts = { { 16.5, 3 }, { 19.5, 6 }, { 16.5, 9 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 4.5, 11.5 }, { 4.5, 10, 0, 0, 0, -2.209 }, { 8.5, 6, -2.209, 0 }, { 19.5, 6 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 7.5, 21 }, { 4.5, 18 }, { 7.5, 15 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 19.5, 12.5 }, { 19.5, 14, 0, 0, 0, 2.209 }, { 15.5, 18, 2.209, 0 }, { 4.5, 18 } },
			closed = false,
			w = 2,
		},
	},
	Stop = { {
		kind = "rrect",
		args = { 6, 6, 12, 12, 2 },
		w = 2,
	} },
	Code = {
		{
			kind = "path",
			pts = { { 8.5, 7 }, { 3.5, 12 }, { 8.5, 17 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 15.5, 7 }, { 20.5, 12 }, { 15.5, 17 } },
			closed = false,
			w = 2,
		},
	},
	More = {
		{
			kind = "dot",
			args = { 5, 12, 1.8 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 12, 1.8 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 19, 12, 1.8 },
			w = 2,
		},
	},
	Settings = {
		{
			kind = "path",
			pts = { { 4, 7 }, { 20, 7 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 4, 12 }, { 20, 12 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 4, 17 }, { 20, 17 } },
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 9, 7, 2.4 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 15, 12, 2.4 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 10.5, 17, 2.4 },
			w = 2,
		},
	},
	Grip = {
		{
			kind = "dot",
			args = { 9, 6, 1.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 15, 6, 1.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 9, 12, 1.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 15, 12, 1.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 9, 18, 1.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 15, 18, 1.6 },
			w = 2,
		},
	},
	EyeOff = {
		{
			kind = "path",
			pts = {
				{ 3, 12, 3, 5, 3, -5 },
				{ 12, 5.5, -2.5, 0, 2.5, 0 },
				{ 21, 12, -3, -5, -3, 5 },
				{ 12, 18.5, 2.5, 0, -2.5, 0 },
			},
			closed = true,
			w = 2,
		},
		{
			kind = "circle",
			args = { 12, 12, 2.6 },
			w = 2,
		},
		{
			kind = "path",
			pts = { { 4, 20 }, { 20, 4 } },
			closed = false,
			w = 2,
		},
	},
	CreateEmitter = {
		{
			kind = "path",
			pts = {
				{ 12, 3, -0.8, 6, 0.8, 6 },
				{ 21, 12, -6, -0.8, -6, 0.8 },
				{ 12, 21, 0.8, -6, -0.8, -6 },
				{ 3, 12, 6, 0.8, 6, -0.8 },
			},
			closed = true,
			w = 2,
		},
	},
	CreateFull = {
		{
			kind = "path",
			pts = { { 12, 3 }, { 20, 7 }, { 20, 17 }, { 12, 21 }, { 4, 17 }, { 4, 7 } },
			closed = true,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 4, 7 }, { 12, 11 }, { 20, 7 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 12, 11 }, { 12, 21 } },
			closed = false,
			w = 2,
		},
	},
	CreatePartEmitter = {
		{
			kind = "path",
			pts = { { 4, 13.5 }, { 12, 10 }, { 20, 13.5 }, { 12, 17 } },
			closed = true,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 4, 13.5 }, { 4, 16.5 }, { 12, 20 }, { 20, 16.5 }, { 20, 13.5 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 12, 17 }, { 12, 20 } },
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 8.5, 6.6, 1.5 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 4, 1.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 15.5, 6.6, 1.5 },
			w = 2,
		},
	},
	CreateAttachmentEmitter = {
		{
			kind = "path",
			pts = {
				{ 5, 11 },
				{ 13, 11 },
				{ 13, 15, 0, 0, 0, 1.657 },
				{ 10, 18, 1.657, 0 },
				{ 8, 18, 0, 0, -1.657, 0 },
				{ 5, 15, 0, 1.657 },
			},
			closed = true,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 7, 11 }, { 7, 7.5 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 11, 11 }, { 11, 7.5 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 9, 18 }, { 9, 21 } },
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 16.4, 8, 1.5 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 19.6, 5, 1.5 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 19.8, 10.4, 1.5 },
			w = 2,
		},
	},
	Solo = {
		{
			kind = "circle",
			args = { 12, 12, 3.2 },
			w = 2,
		},
		{
			kind = "path",
			pts = { { 12, 3.5 }, { 12, 6 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 12, 18 }, { 12, 20.5 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 3.5, 12 }, { 6, 12 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 18, 12 }, { 20.5, 12 } },
			closed = false,
			w = 2,
		},
	},
	Curves = {
		{
			kind = "path",
			pts = { { 3, 19, 0, 0, 8, 0 }, { 21, 5, -8, 0 } },
			closed = false,
			w = 2,
		},
	},
	Ripple = {
		{
			kind = "circle",
			args = { 12, 12, 3 },
			w = 1.5,
		},
		{
			kind = "circle",
			args = { 12, 12, 6 },
			w = 1.5,
		},
		{
			kind = "circle",
			args = { 12, 12, 9 },
			w = 1.5,
		},
	},
	ScrubArrows = {
		{
			kind = "path",
			pts = { { 3, 12 }, { 21, 12 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 7, 8 }, { 3, 12 }, { 7, 16 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 17, 8 }, { 21, 12 }, { 17, 16 } },
			closed = false,
			w = 2,
		},
	},
	WheelArrows = {
		{
			kind = "path",
			pts = { { 12, 4 }, { 12, 20 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 8, 8 }, { 12, 4 }, { 16, 8 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 8, 16 }, { 12, 20 }, { 16, 16 } },
			closed = false,
			w = 2,
		},
	},
	ModeBurst = {
		{
			kind = "dot",
			args = { 12, 12, 2.6 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 19.5, 12, 1.8 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 19.5, 1.8 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 4.5, 12, 1.8 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 4.5, 1.8 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 17.3, 17.3, 1.3 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 6.7, 17.3, 1.3 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 6.7, 6.7, 1.3 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 17.3, 6.7, 1.3 },
			w = 2,
		},
	},
	ModeRepeat = {
		{
			kind = "path",
			pts = {
				{ 21.159, 10.385, 0, 0, 0.784, 4.444 },
				{ 15.181, 20.739, 4.241, -1.543, -4.241, 1.543 },
				{ 3.946, 16.65, 2.257, 3.908, -2.257, -3.908 },
				{ 6.022, 4.876, -3.457, 2.901, 3.457, -2.901 },
				{ 17.978, 4.876, -3.457, -2.901 },
			},
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 14.9, 4.6 }, { 18, 4.9 }, { 17.6, 1.8 } },
			closed = false,
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 12, 1.7 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 7.8, 1 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 15.6, 9.9, 1 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 15.6, 14.1, 1 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 16.2, 1 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 8.4, 14.1, 1 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 8.4, 9.9, 1 },
			w = 2,
		},
	},
	User = {
		{
			kind = "path",
			pts = { { 3, 18, 0, 0, 3.5, 0 }, { 12, 7, -4.5, 0, 4.5, 0 }, { 21, 18, -3.5, 0 } },
			closed = false,
			w = 2,
		},
		{
			kind = "path",
			pts = { { 6.5, 7 }, { 17.5, 7 } },
			closed = false,
			w = 1.5,
		},
		{
			kind = "dot",
			args = { 6.5, 7, 1.7 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 17.5, 7, 1.7 },
			w = 2,
		},
		{
			kind = "dot",
			args = { 12, 7, 2.8 },
			w = 2,
		},
	},
	New = {
		{
			kind = "path",
			pts = {
				{ 12, 3, -0.8, 6, 0.8, 6 },
				{ 21, 12, -6, -0.8, -6, 0.8 },
				{ 12, 21, 0.8, -6, -0.8, -6 },
				{ 3, 12, 6, 0.8, 6, -0.8 },
			},
			closed = true,
			w = 2,
		},
	},
}

return Geometry
