class_name GameState
extends RefCounted

## Pure, headless-testable race/game state machine.
##
## Presentation code (GameManager, scenes, UI) reacts to the state; it never
## decides the legal order of states itself.

enum State { MENU, GARAGE, COUNTDOWN, RACING, PAUSED, RESULTS, FREE_DRIVE }

const STATE_NAMES: Dictionary = {
	State.MENU: "MENU",
	State.GARAGE: "GARAGE",
	State.COUNTDOWN: "COUNTDOWN",
	State.RACING: "RACING",
	State.PAUSED: "PAUSED",
	State.RESULTS: "RESULTS",
	State.FREE_DRIVE: "FREE_DRIVE",
}

## Allowed forward transitions. Re-entering the current state is allowed and is
## treated as a no-op by GameManager so repeated UI presses are harmless.
const ALLOWED_TRANSITIONS: Dictionary = {
	State.MENU: [State.GARAGE, State.COUNTDOWN, State.FREE_DRIVE],
	State.GARAGE: [State.MENU],
	State.COUNTDOWN: [State.RACING, State.PAUSED, State.MENU],
	State.RACING: [State.PAUSED, State.RESULTS, State.MENU],
	# COUNTDOWN is reachable from PAUSED so the pause menu's Restart reloads a
	# race session instead of being refused by the state machine.
	State.PAUSED: [State.RACING, State.FREE_DRIVE, State.COUNTDOWN, State.RESULTS, State.GARAGE, State.MENU],
	State.RESULTS: [State.MENU, State.COUNTDOWN, State.GARAGE, State.FREE_DRIVE],
	State.FREE_DRIVE: [State.PAUSED, State.COUNTDOWN, State.MENU],
}

var current: State = State.MENU


func can_transition_to(next_state: State) -> bool:
	if next_state == current:
		return true
	var allowed: Array = ALLOWED_TRANSITIONS.get(current, [])
	return allowed.has(next_state)


func transition_to(next_state: State) -> bool:
	if not can_transition_to(next_state):
		return false
	current = next_state
	return true


func reset() -> void:
	current = State.MENU


static func state_name(value: State) -> String:
	return str(STATE_NAMES.get(value, "UNKNOWN"))


static func is_driving(value: State) -> bool:
	return value == State.RACING or value == State.FREE_DRIVE
