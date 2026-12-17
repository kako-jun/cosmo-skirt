extends RefCounted
## Cosmo Skirt — which SF tool each hand holds (Issue #9). The one place
## this state lives: hand_tool_ui.gd writes it, main.gd and the harness read
## it. The hands are interchangeable: both draw from the same tools
## (sf_tool.gd) and may hold the same one. Everything is held from the start;
## there is no pickup and no inventory.

const SfTool := preload("res://sf_tool.gd")

static var held := {"left": 0, "right": 1}


static func tool_of(hand: String) -> int:
	return int(held.get(hand, 0))


static func set_tool(hand: String, idx: int) -> void:
	if held.has(hand):
		held[hand] = clampi(idx, 0, SfTool.COUNT - 1)
