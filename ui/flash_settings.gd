class_name FlashSettings
extends RefCounted
## The player's "Reduce Flashes" setting (owner, 2026-12-05), for players
## sensitive to flashing light: one setting, read by every flashing effect.
## Cosmetic and per client; nothing that decides play reads it.
##
## - Hyperspace lightning: dim, gentle flashes (HyperspaceFlashes.reduced).
## - Jump gates and jump points: the shared flash and washout materials are
##   turned down to [constant FLARE_STRENGTH] and [constant WASHOUT_STRENGTH]
##   ([method apply]). The gate's pylons strobe fast (every 0.04 s), so dimming
##   them is what matters; the washout whites out the whole view near a gate.
##   Its BurstLight strobes too: ReducibleFlashLight dims it.
## - The cockpit flash going into hyperspace: dark instead of white
##   ([constant COCKPIT_COLOR]). It still hides the zone switch, without a burst
##   of light.

const SECTION := "graphics"
const KEY := "reduce_flashes"
const FLARE_MATERIAL := preload("res://ships/jump_gates/four_pylon/jump_flash.tres")
const WASHOUT_MATERIAL := preload("res://ships/jump_gates/four_pylon/jump_washout.tres")
const FLARE_STRENGTH := 0.25
const WASHOUT_STRENGTH := 0.15
## Flashing lights (ReducibleFlashLight: the gate's BurstLight, which strobes).
const LIGHT_STRENGTH := 0.2
const COCKPIT_COLOR := Color(0.06, 0.012, 0.008)


## Whether the player asked for reduced flashes (default off).
static func reduced() -> bool:
	return PlayerConfig.get_config(SECTION, KEY, false) == true


## Saves [param on] and applies it to the shared materials.
static func set_reduced(on: bool) -> void:
	PlayerConfig.set_config(SECTION, KEY, on)
	apply()


## Puts the setting on the shared flash materials (every gate and jump point
## uses the same ones). Called at startup and when the setting changes.
static func apply() -> void:
	var on := reduced()
	FLARE_MATERIAL.set_shader_parameter(&"flash_strength", FLARE_STRENGTH if on else 1.0)
	WASHOUT_MATERIAL.set_shader_parameter(&"flash_strength", WASHOUT_STRENGTH if on else 1.0)
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		tree.call_group(ReducibleFlashLight.GROUP, &"apply_setting")


## The cockpit flash's colour.
static func cockpit_color() -> Color:
	return COCKPIT_COLOR if reduced() else Color.WHITE
