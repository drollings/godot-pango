class_name ObliqueView
extends RefCounted

## Shared oblique sprite view mapping (never top-down rotated bodies):
## SIDE for horizontal facing, FRONT when facing toward the camera (down),
## BACK when facing away (up). Player.View and Enemy.View alias this enum.

enum View { SIDE, FRONT, BACK }


static func mode_for(facing: Vector2i) -> int:
	if facing.y < 0:
		return View.BACK
	if facing.y > 0:
		return View.FRONT
	return View.SIDE


static func name_for(facing: Vector2i) -> String:
	return View.keys()[mode_for(facing)]
