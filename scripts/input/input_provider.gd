class_name InputProvider
extends RefCounted
## Device-independent input interface. A provider turns raw device input into a normalised
## board target inclination: x = right side down (+), z = near side down (+), each in -1..1.

var active: bool = false  ## true while the player is actively steering with this device

## Called every physics tick with the current target; returns the new target.
func update(_delta: float, target: Vector2) -> Vector2:
	return target

func handle_event(_event: InputEvent) -> void:
	pass

func recenter() -> void:
	pass
