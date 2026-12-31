class_name Purse
extends Node
## What the local player has (economy slice 3, #31): their money, what they may
## spend for their faction, the cargo of the ship they are aboard, and the holds
## of ships stored where they are that they may trade with (hangars #49). The
## server sends each player's client its own, only when it changes, and nobody
## else's; the balance on the HUD and the trade screen read it here. A child of
## Galaxy on server and clients alike, since an RPC needs the same node path.
##
## It asks the ledger a few times a second instead of listening: money moves in
## many places (trade, fees, later wages and taxes), and none need to know of this.

const INTERVAL := 0.25
## A player with nothing, before the server has said anything.
const NOTHING := {"money": 0, "budget": -1, "cargo": {}, "capacity": 0.0, "holds": [], "short_of": [],
		"patrol": {}, "must_dock": false, "yours": {}, "factions": {}, "cargo_budget": -1, "share": 0, "cut": 0, "leads": {},
		"lots": {}, "merit": {}}

## The server has said what this player has.
var known := false
## The player's own credits.
var money := 0
## Credits they may spend at once from their faction's treasury; -1: none of it is theirs to spend.
var budget := -1
## Good ID -> units in the hold of the ship they are aboard, and its size in m3
## (0: no hold).
var cargo := {}
var capacity := 0.0
## Of cargo, what they paid for, and what their faction did (CargoPayers): good ID -> units.
## The rest is somebody else's. The rows of holds have the same.
var yours := {}
var factions := {}
## What those cost, for the trade screen (SaleQuote): {"yours", "factions"}, each good ID ->
## [units, paid, payer, payer ID] lots in the order a sale takes them.
var lots := {}
## Credits of their faction's money they may still spend on cargo; -1: none (Economy.may_buy_cargo).
var cargo_budget := -1
## Percent of the profit their faction takes from their own trades, and they get from its.
var share := 0
var cut := 0
## The faction they lead, for its panel (LeaderPanel, #102): {"name", "share", "cargo_limit"}; {}: none.
var leads := {}
## The holds of ships kept in the hangars of the station they are aboard that
## they may trade with (hangars #49, StoredHold.rows_for): {id, content_id,
## hangar, cargo, capacity}. Theirs alone: who may use a ship, and what it
## carries, is nobody else's business (fog of war).
var holds: Array = []

## Goods the ship or station they are aboard needs and has none of (LifeSupport.
## short_of). Told only to those aboard: its state is nobody else's business.
var short_of: Array = []

## Their patrol shift under way (economy slice 7b, PatrolShifts.status_of): the
## next waypoint, relative to its anchor, hits so far, when it ends; {} with none.
var patrol := {}
## Their last patrol is over: they must dock before they take another (PatrolShifts.must_dock).
var must_dock := false
## Their merit and rank (Merit.status_of); {} where none is earned. The rank is the real one,
## under cover too: this goes to nobody else.
var merit := {}

var _galaxy: Galaxy
var _since := 0.0
var _sent := {}  # Server: peer -> what it was last told.


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy
	name = "Purse"


func _ready() -> void:
	multiplayer.peer_disconnected.connect(forget_peer)


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and _galaxy.has_world():
		update()


## Server: tells every player here what changed for them.
func update() -> void:
	var here := multiplayer.get_unique_id()
	for peer: int in [here] + Array(multiplayer.get_peers()):
		var player: Player = _galaxy.get_node("Players").find_player_by_netid(peer)
		var character := _galaxy.zones.player_character(player.player_id) if player else null
		if character == null or not changed_for(peer, character):
			continue
		if peer == here:
			receive(_sent[peer])
		else:
			receive.rpc_id(peer, _sent[peer])


## Server: whether [param peer] (playing [param character]) must be told again;
## then it counts as told.
func changed_for(peer: int, character: Character) -> bool:
	var now := purse_of(character)
	if _sent.get(peer) == now:
		return false
	_sent[peer] = now
	return true


## Server: what [param character] has, as their client is told.
func purse_of(character: Character) -> Dictionary:
	var economy := _galaxy.state.economy
	var out := NOTHING.duplicate(true)
	out.money = economy.wallet_of(character).balance
	out.budget = economy.budget_left(character)
	out.cargo_budget = economy.cargo_budget_left(character)
	if character.faction:
		var terms := economy.trade_terms(character.faction)
		out.share = terms.share
		out.cut = terms.cut
		if character.faction.led_by(character):
			out.leads = {"name": character.faction.resource_name, "share": terms.share,
					"cargo_limit": terms.cargo_limit}
	var ship := character.current_ship
	var hold := ship.cargo if ship and not ship.is_station else null
	if hold and hold.exists():
		out.capacity = hold.capacity_m3
		for id in hold.goods():
			out.cargo[id] = hold.units(id)
		out.merge(whose(hold, character), true)
	if ship:
		out.short_of.assign(LifeSupport.short_of(ship))
	out.holds.assign(StoredHold.rows_for(character))  # Untyped: compared with what was sent.
	out.patrol = _galaxy.patrol_shifts.status_of(character)
	out.must_dock = _galaxy.patrol_shifts.must_dock(character)
	out.merit = _galaxy.merit.status_of(character)
	return out


## Server: of what is in [param hold], {"yours", "factions"}: what [param character] may sell, as
## good ID -> units; and "lots", what it cost (lots).
static func whose(hold: CargoHold, character: Character) -> Dictionary:
	var out := {"yours": {}, "factions": {}, "lots": {"yours": {}, "factions": {}}}
	var buyer := character.get_player_id() if character.is_player() else 0
	var may := {"yours": CargoPayers.is_own.bind(character), "factions": CargoPayers.is_factions.bind(character)}
	for id in hold.goods():
		for side: String in may:
			var rows := hold.lots_to_take(id, may[side], buyer).map(func(lot: CargoLot) -> Array:
					return [lot.units, lot.paid, lot.payer, lot.payer_id])
			if not rows.is_empty():
				out[side][id] = rows.reduce(func(sum: int, row: Array) -> int: return sum + int(row[0]), 0)
				out.lots[side][id] = rows
	return out


## A faction's leader asks to change its terms (FactionLeaders.set_terms, which checks that
## the sender leads). Who asks comes from the connection.
@rpc("any_peer", "call_local", "reliable")
func request_terms(new_share: int, cargo_limit: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = multiplayer.get_unique_id()  # The host asking itself.
	var player: Player = _galaxy.get_node("Players").find_player_by_netid(sender)
	var character := _galaxy.zones.player_character(player.player_id) if player else null
	var why := FactionLeaders.set_terms(_galaxy, character, new_share, cargo_limit)
	if why:
		Log.log(["Peer ", sender, " asks to change a faction's terms: ", why], Log.MessageType.WARNING)


@rpc("authority", "call_remote", "reliable")
func receive(data: Dictionary) -> void:
	money = data.money
	budget = data.budget
	cargo = data.cargo
	capacity = data.capacity
	holds = data.get("holds", [])
	short_of = data.get("short_of", [])
	patrol = data.get("patrol", {})
	must_dock = data.get("must_dock", false)
	# A server from before #97 says nothing of whose cargo it is: any of it can be sold there.
	yours = data.get("yours", cargo)
	factions = data.get("factions", cargo if budget >= 0 else {})
	cargo_budget = data.get("cargo_budget", budget)
	share = data.get("share", 0)
	cut = data.get("cut", 0)
	leads = data.get("leads", {})
	lots = data.get("lots", {})  # Not from a server before #96.
	merit = data.get("merit", {})  # Nor this before #111.
	known = true


## Server: [param peer] left; if it comes back it is told again.
func forget_peer(peer: int) -> void:
	_sent.erase(peer)


## The world ended, or this machine left it: the next one's money is new.
func forget_world() -> void:
	_sent.clear()
	receive(NOTHING.duplicate(true))
	known = false
