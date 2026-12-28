class_name DamageNotice
extends Label
## Client: one line when a system of the ship the local player flies is newly hit
## or lost (#91): "Top left main engine hit". Steady text, never flashing. What is
## damaged, and how badly, stays on DamagePanel.
##
## Quiet under sustained fire: a part's hits are news again only after QUIET_MSEC
## without one, and a hit never replaces a notice still showing (a part whose first
## hit went untold is told at its next). A loss always shows, over a hit, and under
## the losses still showing. A ship just taken starts from the damage it has.

const INTERVAL := 0.1
const SHOW_MSEC := 4000
## A part hit again within this is still the same attack.
const QUIET_MSEC := 10000
const NEVER := -1
## Losses named at once, the latest ones.
const MAX_LOSSES := 3

var _galaxy: Galaxy
var _since := 0.0
var _ship_id := 0  # Instance ID of the ship _parts are of.
var _parts: Array[ShipPart] = []
var _worked: Array[float] = []  # Each part's efficiency when last looked at.
var _last_hit: Array[int] = []  # When each was last hit; NEVER before.
var _losses := PackedStringArray()  # The losses the notice names now, oldest first.
var _shown_at := 0


func _init() -> void:
	name = "DamageNotice"
	visible = false
	modulate = Color(1.0, 0.8, 0.35)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER)
	offset_top = 92.0  # Under the aiming marks, over the Starfury's cockpit display.
	offset_bottom = 124.0
	offset_left = -320.0
	offset_right = 320.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_font_size_override("font_size", 22)
	add_theme_constant_override("outline_size", 6)  # Readable over a bright station.
	add_theme_color_override("font_outline_color", Color.BLACK)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	update(Time.get_ticks_msec())


## Looks at the ship the player flies at [param now] (milliseconds).
func update(now: int) -> void:
	var ship := ForwardMarker.flown_by(_galaxy.zones.player_character(LocalGameManager.player_id))
	var id := ship.get_instance_id() if ship else 0
	if id != _ship_id:
		_ship_id = id
		_start_with(ship)
	if visible and now - _shown_at >= SHOW_MSEC:
		_clear()
	var lost := false
	var hit := -1  # The part whose hit is news.
	for i in _parts.size():
		var part := _parts[i]
		var works := part.efficiency()
		if works > _worked[i]:
			_last_hit[i] = NEVER  # Repaired: the next hit is news.
		elif works < _worked[i]:
			if part.is_lost():
				lost = true
				_losses.append("%s lost" % part.name)
			elif _last_hit[i] != NEVER and now - _last_hit[i] < QUIET_MSEC:
				_last_hit[i] = now  # Still the same attack.
			elif hit < 0:
				hit = i
		_worked[i] = works
	if lost:
		_losses = _losses.slice(-MAX_LOSSES)
		_show("\n".join(_losses), now)
	elif hit >= 0 and not visible:
		_last_hit[hit] = now
		_show("%s hit" % _parts[hit].name, now)


func _clear() -> void:
	visible = false
	_losses.clear()


func _start_with(ship: Ship) -> void:
	_clear()
	_parts.clear()
	if ship:
		_parts = ShipPart.all_of(ship)
	_worked.assign(_parts.map(func(part: ShipPart) -> float: return part.efficiency()))
	_last_hit.resize(_parts.size())
	_last_hit.fill(NEVER)


func _show(what: String, now: int) -> void:
	text = what
	visible = true
	_shown_at = now
