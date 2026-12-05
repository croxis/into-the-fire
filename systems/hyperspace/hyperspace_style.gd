class_name HyperspaceStyle
extends Node3D
## How hyperspace looks from inside: one style scene per look (classic Babylon 5
## now, a "modern" one later, a mod's), chosen by each client (owner,
## 2026-12-05), like VortexStyle. Purely cosmetic: it is made only on machines
## that draw (HyperspaceVisual), never on a dedicated server, and nothing that
## decides play reads it. Low visibility here is only for the eye; sensor range
## is gameplay and lives with the sensors.
##
## A style holds everything it draws, its WorldEnvironment included (the
## hyperspace zone has none of its own). Hyperspace is thousands of km across,
## so a style never fills it: a sky is drawn at infinity, fog is by distance
## from the camera, and anything placed in space follows the camera.

## Its name in the options menu ("Classic").
@export var title := ""

## Quality presets (graphics/hyperspace_quality). What each costs is the
## style's own; HIGH may add things, LOW must stay close to free.
enum Quality { LOW, MEDIUM, HIGH }


## Applies the player's settings. Called once it is in the tree, and again
## whenever the options menu changes them. [param reduce_flashes]: dim, gentle
## flashes, no sudden change of brightness (photosensitivity).
func apply_settings(_quality: Quality, _reduce_flashes: bool) -> void:
	pass
