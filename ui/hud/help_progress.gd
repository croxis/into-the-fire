class_name HelpProgress
extends RefCounted
## The player's "Show Help" option (#99; owner, 2026-12-27; on by default), and what they
## have shown they know: a hint goes for good once used USES times. Kept on this
## computer (PlayerConfig), not in the world. Turning the option on starts the help over.

const SECTION := "help"
const SHOW_KEY := "show_help"
const USED_KEY := "used"
const USES := 3

## False in tests and automated runs, which must not use up the player's own help.
var persist := true

var _used := {}  # Hint ID -> times used, while not persisting.


static func wanted() -> bool:
	return PlayerConfig.get_config(SECTION, SHOW_KEY, true) == true


static func set_wanted(on: bool) -> void:
	if on and not wanted():
		PlayerConfig.erase_section_key(SECTION, USED_KEY)
	PlayerConfig.set_config(SECTION, SHOW_KEY, on)


func knows(hint: StringName) -> bool:
	return int(_counts().get(String(hint), 0)) >= USES


## One use of [param hint]; [param all] when once is enough to know it.
func used(hint: StringName, all := false) -> void:
	if knows(hint):
		return
	var counts := _counts().duplicate()
	counts[String(hint)] = USES if all else int(counts.get(String(hint), 0)) + 1
	if persist:
		PlayerConfig.set_config(SECTION, USED_KEY, counts)
	else:
		_used = counts


func _counts() -> Dictionary:
	if not persist:
		return _used
	var saved: Variant = PlayerConfig.get_config(SECTION, USED_KEY, {})
	return saved if saved is Dictionary else {}
