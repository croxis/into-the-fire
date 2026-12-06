class_name ReducibleFlashLight
extends OmniLight3D
## A light that flashes (the jump gate's BurstLight, animated by its
## JumpPointAnimation), dimmed by the player's Reduce Flashes (FlashSettings).
## The animation drives light_energy, so this dims its colour instead: the same
## light, [constant FlashSettings.LIGHT_STRENGTH] as bright.

const GROUP := &"reducible_flash_light"

var _base_color := Color.WHITE


func _ready() -> void:
	_base_color = light_color
	add_to_group(GROUP)
	apply_setting()


## Dims or restores it to match FlashSettings.reduced().
func apply_setting() -> void:
	light_color = _base_color * (FlashSettings.LIGHT_STRENGTH if FlashSettings.reduced() else 1.0)
	light_color.a = _base_color.a
