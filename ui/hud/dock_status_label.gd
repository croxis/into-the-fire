class_name DockStatusLabel
extends Label
## Client: one line on the HUD saying where the player's ship stands with a
## carrier's deck (deck control slice 3): cleared for a bay and how long it
## holds, waiting and how many ships go first, denied, or refused. From the ship's
## dock_status, which the server sends (DeckControl.status_of, Ship.comms.request_docking).
## ContactBrackets marks the cleared bay itself.

const INTERVAL := 0.25
## A refusal is shown this long, then goes (nothing follows it to clear it).
const REFUSED_USEC := 5_000_000

var _galaxy: Galaxy
var _since := 0.0


func _init() -> void:
	name = "DockStatusLabel"
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_top = 48.0
	offset_left = -260.0
	offset_right = 260.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := me.current_ship if me else null
	var status: Dictionary = own.comms.dock_status if own else {}
	text = text_for(status, carrier_name(_galaxy, status))
	visible = own != null and shows(own, Time.get_ticks_usec())
	if own and own.is_docked():
		text = docked_text(own)
		visible = true


## The line for a capital ship held at a station's dock (CapitalDocking).
static func docked_text(ship: Ship) -> String:
	var station := ship.docking.station()
	var where := String(station.name) if station else "the station"
	return "Leaving %s" % where if ship.docking.is_leaving() else "Docked at %s" % where


## Whether [param ship]'s status is worth a line at [param now_usec]: a
## refusal only for REFUSED_USEC.
static func shows(ship: Ship, now_usec: int) -> bool:
	if ship.comms.dock_status.get("state", "") == "refused":
		return now_usec - ship.comms.dock_status_usec <= REFUSED_USEC
	return text_for(ship.comms.dock_status, "") != ""


## The carrier's name for [param status], from the ships this client knows.
static func carrier_name(galaxy: Galaxy, status: Dictionary) -> String:
	var carrier := find_carrier(galaxy, status)
	return String(carrier.name) if carrier else "the carrier"


## The carrier [param status] is about, if this client knows it.
static func find_carrier(galaxy: Galaxy, status: Dictionary) -> Ship:
	if galaxy == null or not status.has("carrier"):
		return null
	for system in galaxy.zones.systems():
		for s in system.get_ships():
			if s.ship_id == status.carrier:
				return s
	return null


## The line for [param status] at [param carrier]; "" for nothing to say.
static func text_for(status: Dictionary, carrier: String) -> String:
	match status.get("state", "none"):
		"cleared":
			var s: int = status.get("seconds", 0)
			return "Cleared to dock at %s, %s (%d:%02d left)" % [carrier, DeckControl.bay_title(status.get("bay", "")),
					s / 60, s % 60]
		"waiting":
			var ahead: int = status.get("ahead", 0)
			var turn := "you're next" if ahead == 0 else "%d ship%s ahead of you" % [ahead, "" if ahead == 1 else "s"]
			return "Waiting for a free docking bay at %s: %s" % [carrier, turn]
		"denied":
			return "Docking denied at %s: ask again in %d s" % [carrier, status.get("seconds", 0)]
		"refused":
			return "%s refuses docking: %s" % [carrier, status.get("reason", "")]
	return ""
