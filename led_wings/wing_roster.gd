class_name WingRoster
extends Node
## What the local player's client knows of the wing they lead or fly in (#114): who is in it and
## what each was ordered, for the wing menu and the list on the HUD. The records (LedWings) are the
## server's alone. A child of Galaxy (Galaxy.wing_roster) on server and clients alike, since an RPC
## needs the same node path; it works as Purse does.
##
## - Only the wing's own leader and members are sent it, each when it changes: anyone in it may be a
##   Raider under cover.
## - The name of a target only while that player's own side sees it: "a contact" otherwise.
## - It says names and orders, never where anyone is or what is left of their hull. Those the HUD
##   takes from the ships this machine knows (ship_of), so fog of war decides them: a wingman out of
##   sight is "no contact".
## - Everything goes by pilot ID, which outlasts a ship: each launch and jump makes a new node.

signal changed

const INTERVAL := 0.25
## A player in no wing, whose side lends none.
const NOTHING := {"in_wing": false, "leading": false, "pilots": 0, "needs": "", "leader": [0, ""], "members": []}

## They lead a wing or fly in one. Not which: IDs count up, so one would say how many others there are.
var in_wing := false
## They lead it.
var leading := false
## In no wing: the most pilots their rank may summon. 0 with `needs`: the rank it takes; 0
## without: their side lends none.
var pilots := 0
var needs := ""
## [pilot ID, name with title] of its leader.
var leader: Array = [0, ""]
## Everyone else in it, in its own order: [pilot ID, name with title, LedWings.Order, the name of the ship it
## is about, "" for none].
var members: Array = []

var _galaxy: Galaxy
var _since := 0.0
var _sent := {}  # Server: peer -> what it was last told.
var _names: Dictionary[int, String] = {}  # Server: of pilots between two ships, who have no character.
var _marks: Dictionary[int, String] = {}  # Pilot ID -> what marks their ship.


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy
	name = "WingRoster"


func _ready() -> void:
	multiplayer.peer_disconnected.connect(func(peer: int) -> void: _sent.erase(peer))  # Back, it is told again.


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and _galaxy.has_world():
		update()


## Server: tells every player here what changed in their wing.
func update() -> void:
	var here := multiplayer.get_unique_id()
	for peer: int in [here] + Array(multiplayer.get_peers()):
		var character := _galaxy.replicator._character_of(peer)
		if character == null:
			continue  # Between two ships.
		var now := roster_of(character)
		if _sent.get(peer) == now:
			continue
		_sent[peer] = now
		if peer == here:
			receive(now)
		else:
			receive.rpc_id(peer, now)


## Server: what [param c]'s client is told.
func roster_of(c: Character) -> Dictionary:
	var out := NOTHING.duplicate(true)
	var wings := _galaxy.led_wings
	var led := wings.led_by(c.pilot_id)
	var w := led if led else wings.wing_of(c.pilot_id)
	if w == null:
		var rules := c.faction.wing_rules if c.faction else null
		if rules:
			out.pilots = rules.pilots_for(c.rank, c.faction.get_ranks())
			out.needs = "" if out.pilots else rules.first_rank(c.faction.get_ranks())
		return out
	out.in_wing = true
	out.leading = led != null
	out.leader = [w.leader_pilot_id, _name_of(w.leader_pilot_id)]
	var names := {}  # Ship ID -> what they may read of it: the whole wing often has one target.
	for id in w.members:
		var given := w.given_to(id)
		if given.has_target() and not names.has(given.target_id):
			names[given.target_id] = _target_name(c, given)
		out.members.append([id, _name_of(id), given.kind, names[given.target_id] if given.has_target() else ""])
	return out


func _target_name(c: Character, given: WingOrder) -> String:
	var ship := CrewOrders.ship_by_id(_galaxy, given.system, given.target_id)
	return String(ship.name) if ship and _galaxy.led_wings.knows(c, ship) else "a contact"


func _name_of(pilot_id: int) -> String:
	var c := _galaxy.zones.character_by_pilot_id(pilot_id)
	if c:
		_names[pilot_id] = c.titled_name()
	return _names.get(pilot_id, "Pilot")


@rpc("authority", "call_remote", "reliable")
func receive(data: Dictionary) -> void:
	in_wing = data.in_wing
	leading = data.leading
	pilots = data.pilots
	needs = data.needs
	leader = data.leader
	members = data.members
	_marks.clear()
	if in_wing:
		_marks[int(leader[0])] = "L"
	for i in members.size():
		_marks[int(members[i][0])] = str(i + 1)
	changed.emit()


## The world ended, or this machine left it.
func forget_world() -> void:
	_sent.clear()
	_names.clear()
	receive(NOTHING.duplicate(true))


## Where [param pilot_id] is among its members, or -1.
func place_of(pilot_id: int) -> int:
	return members.find_custom(func(m: Array) -> bool: return m[0] == pilot_id)


## What marks [param ship] on the HUD as one of the player's wing: its pilot's number in the
## list, "L" for its leader; "" for any other ship. Small craft only.
func mark_of(ship: SpaceObject) -> String:
	if not in_wing or not ship is Ship or ship.is_station or ship.is_capital:
		return ""
	for c in (ship as Ship).get_crew():
		if _marks.has(c.pilot_id) and not c.is_queued_for_deletion():
			return _marks[c.pilot_id]
	return ""


## The ship [param pilot_id] is aboard, as far as [param me] can see: in the same system and
## known to this machine. The host's has every ship, so it asks as its brackets do (FogOfWar.marks).
func ship_of(pilot_id: int, me: Character) -> Ship:
	var own := me.current_ship if me else null
	var c := _galaxy.zones.character_by_pilot_id(pilot_id) if own else null
	var ship := c.current_ship if c else null
	if ship == null or ship.is_queued_for_deletion() or System.find_for(ship) != System.find_for(own):
		return null
	return ship if ship == own or _galaxy.fog.marks(ship) else null
