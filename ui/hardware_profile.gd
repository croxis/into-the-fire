class_name HardwareProfile
extends RefCounted
## Recognises the hardware the game runs on, so the first launch can pick
## defaults that suit it (owner, 2026-12-29: a Steam Deck starts with shadows
## Low). Per client; nothing that decides play reads it.
##
## Detection reads the board's DMI identity, which tells the Deck (Valve,
## "Jupiter" LCD or "Galileo" OLED) from the Steam Machine (Valve, "Fremont").
## Steam's SteamDeck variable is only an override: "0" says no, and "1" counts
## when the DMI can't be read. Measured 2026-12-29: both machines report
## VARIANT_ID=steamdeck in /etc/os-release, so that is not used.

const DECK_PRODUCTS := ["Jupiter", "Galileo"]
const SETUP_SECTION := "setup"
const DEFAULTS_KEY := "defaults_applied"
## The graphics keys a player may already have chosen. Any of them means the
## player has been here before, so the defaults leave their choices alone.
const CHOICE_KEYS := ["msaa", "taa", "vsync", "windowed", ShadowSettings.KEY]


## Whether this machine is a Steam Deck.
static func is_steam_deck() -> bool:
	return classify_steam_deck(_dmi("sys_vendor"), _dmi("product_name"),
			OS.get_environment("SteamDeck"))


## The decision, with the inputs passed in so tests can check it.
static func classify_steam_deck(vendor: String, product: String, env: String) -> bool:
	if env == "0":
		return false
	if vendor == "Valve":
		return product in DECK_PRODUCTS
	return env == "1" and vendor == ""


## Runs once, at the first launch. A Steam Deck gets the Deck defaults unless
## the player already has graphics choices. Every machine gets the window
## defaults (monitor size, Borderless Fullscreen) for any key not yet saved.
## The marker is saved either way.
static func apply_first_launch_defaults(deck: bool) -> void:
	if PlayerConfig.has_section_key(SETUP_SECTION, DEFAULTS_KEY):
		return
	if deck and not _has_graphics_choice():
		PlayerConfig.set_config("graphics", ShadowSettings.KEY, ShadowSettings.Quality.LOW)
	_apply_window_defaults()
	PlayerConfig.set_config(SETUP_SECTION, DEFAULTS_KEY, true)


static func _apply_window_defaults() -> void:
	if not PlayerConfig.has_section_key("graphics", "resolution_x"):
		var size := DisplayServer.screen_get_size()
		PlayerConfig.set_config("graphics", "resolution_x", size.x)
		PlayerConfig.set_config("graphics", "resolution_y", size.y)
	if not PlayerConfig.has_section_key("graphics", "windowed"):
		PlayerConfig.set_config("graphics", "windowed", DisplayServer.WINDOW_MODE_FULLSCREEN)


static func _has_graphics_choice() -> bool:
	for key in CHOICE_KEYS:
		if PlayerConfig.has_section_key("graphics", key):
			return true
	return false


static func _dmi(field: String) -> String:
	var file := FileAccess.open("/sys/class/dmi/id/" + field, FileAccess.READ)
	return file.get_line().strip_edges() if file else ""
