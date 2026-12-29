--!strict
-- What the mouse controls and what they do holds and can do.

export type Spec = {
	group: string,
	id: string,
	title: string,
	button: string,
	zone: string,
	factory: string,
	choice: string,
	hint: string,
	zoneId: string,
	kind: string,
	action: string,
	allowOff: boolean,
}

export type Gesture = { ctrl: boolean, shift: boolean, alt: boolean, button: string, action: string }

export type Conflict = {
	id: string,
	title: string,
	builtin: boolean,
	swappable: boolean,
	message: string,
	replacement: string?,
	canTurnOff: boolean,
}

return nil
