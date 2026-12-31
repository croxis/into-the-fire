class_name LedWings
extends Node
## Wings that players lead (documentation/wing_leaders.md; owner, 2026-12-30 and 2026-12-31):
## summoned from their home base, ordered, paid and sent home. A child of Galaxy
## (Galaxy.led_wings); the records are WorldState.led_wings.
##
## - Clients ask by the request_* RPCs. The server finds out who asks from the connection,
##   checks rank, place, money and wing, and answers with a line on their HUD, theirs alone.
##   Nobody outside a wing hears of it: a leader or member may be a Raider under cover.
## - Its NPC pilots hold one LED_WING order, which EscortDuty and the escort tree fly with the
##   leader as the charge (_follow). They hold formation and don't fight (holds_fire). One too
##   damaged goes home, as an escort does: the order loses its claim, and check() notices.
## - Players who joined hold no order: they are told what the leader wants and do as they like.
## - Wages are paid ahead, for PAY_SECONDS at a time, whole or not at all: a pilot's first as they
##   launch, so summoning a wing and sending it back from the hangar costs nothing, however often.
## - Rank is asked only at the summons: a demoted leader keeps the wing.
##
## Tests drive it with check().

## What a leader may order. Sent as numbers: new ones go at the end.
enum Order { FORM_UP, RETURN_TO_BASE }

## How far from their base (m) a leader in flight may summon a wing.
const RANGE := 50_000.0
const PAY_SECONDS := 300.0
## A leader disconnected or docked this long has the wing no more.
const AWAY_SECONDS := 120.0
const CHECK_TICKS := 30

var _galaxy: Galaxy
var _last_check := -CHECK_TICKS
## Player ID -> a line for whoever just lost their ship, for when they are back.
var _news: Dictionary[int, String] = {}


func _init(galaxy: Galaxy) -> void:
	name = "LedWings"
	_galaxy = galaxy


func _process(_delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and _galaxy.has_world() \
			and NetworkTime.tick - _last_check >= CHECK_TICKS:
		_last_check = NetworkTime.tick
		check(float(CHECK_TICKS) / NetworkTime.tickrate)


# What clients ask ----------------------------------------------------------------

## A player asks for a wing from their home base.
@rpc("any_peer", "call_local", "reliable")
func request_summon() -> void:
	var c := _sender()
	if c:
		_tell(c, summon(c))


## A player gives [param order] (Order) to their wing, or with [param pilot_id] to that one.
@rpc("any_peer", "call_local", "reliable")
func request_order(order: int, pilot_id: int) -> void:
	var c := _sender()
	if c:
		_tell(c, give_order(c, order, pilot_id))


## A player asks to fly in the wing of the player called [param leader_name].
@rpc("any_peer", "call_local", "reliable")
func request_join(leader_name: String) -> void:
	var c := _sender()
	if c:
		_tell(c, join(c, leader_name))


@rpc("any_peer", "call_local", "reliable")
func request_leave() -> void:
	var c := _sender()
	if c:
		_tell(c, leave(c))


## Server: the character of whoever sent the request being handled; null on a client, or with none.
func _sender() -> Character:
	if not multiplayer.is_server() or not _galaxy.has_world():
		return null
	var peer := multiplayer.get_remote_sender_id()
	return _galaxy.replicator._character_of(peer if peer else multiplayer.get_unique_id())


# Summons -------------------------------------------------------------------------

## Server: [param c] summons a wing. Returns what to tell them.
func summon(c: Character) -> String:
	var why := refusal(c)
	if why:
		Log.log([c.name, " summons a wing: ", why], Log.MessageType.INFO)
		return "No wing: " + why
	var base := base_of(c)
	var pilots := free_pilots(c, base)
	var order := _galaxy.state.objectives.post(Objective.Type.LED_WING, c.pilot_id, base.faction_id, pilots.size(), {
		"anchor_ship_id": base.ship_id,
		"npcs_only": true,
		"places": pilots.map(func(p: Character) -> int: return p.pilot_id),
		"system": String(System.find_for(base).name),
	}, "Fly with %s" % c.name)
	EscortDuty.give_to(_galaxy, order, pilots)
	if order.is_closed():
		return "No wing: %s has no pilots free" % base.name
	var w := LedWing.new()
	w.id = _galaxy.ids.next_led_wing()
	w.faction_id = c.faction_id
	w.base_id = base.ship_id
	w.leader_pilot_id = c.pilot_id
	w.members = order.claims.duplicate()
	w.payer_account_id = payer_of(c).id
	_galaxy.state.objectives.set_params(order.id, {"wing_id": w.id})
	_galaxy.state.led_wings[w.id] = w
	var cost := w.members.size() * c.faction.wing_rules.wage
	_follow(order, c, base)
	Log.log([c.name, " summons ", w.members.size(), " pilots from ", base.name], Log.MessageType.INFO)
	return "%s from %s with you, %d cr every 5 minutes%s" % [_count(w.members.size()), base.name, cost,
			". Launch within 2 minutes" if is_away(c) else ""]


## Why [param c] may not summon a wing now, or "".
func refusal(c: Character) -> String:
	var rules := c.faction.wing_rules if c.faction else null
	if rules == null:
		return "your side lends none"
	var ladder := c.faction.get_ranks()
	if rules.pilots_for(c.rank, ladder) == 0:
		return "you must be a %s" % rules.first_rank(ladder)
	if led_by(c.pilot_id):
		return "you lead one already"
	if wing_of(c.pilot_id):
		return "leave the one you are in first"
	var base := base_of(c)
	if base == null:
		return "you have no home base"
	if c.current_ship == base:
		if base.ready_room() and c.current_console != base.ready_room():
			return "ask from the ready room"
	elif is_away(c):
		return "ask from the ready room of %s, or in flight near it" % base.name
	elif System.find_for(c.current_ship) != System.find_for(base) \
			or c.current_ship.global_position.distance_to(base.global_position) > RANGE:
		return "you are more than %d km from %s" % [roundi(RANGE / 1000.0), base.name]
	elif EscortDuty.order_for(_galaxy, c.current_ship.ship_id):
		return "send your escort home first"  # They would fly in the same places.
	var pilots := free_pilots(c, base)
	if pilots.is_empty():
		return "%s has no pilots free" % base.name
	var cost := pilots.size() * rules.wage
	if payer_of(c).balance < cost:
		return "it costs %d cr, which %s" % [cost, "you don't have" if rules.leader_pays
				else c.faction.resource_name + " can't pay"]
	return ""


## The station or carrier whose air group [param c] is in, wherever it is, or null.
func base_of(c: Character) -> Ship:
	var base := EscortDuty.ship_anywhere(_galaxy, c.wing_carrier_id) if c.wing_carrier_id else null
	return base if base and base.has_launch_bays() and not Hostility.hostile(base.faction, c.faction, base) else null


## The NPC pilots [param base] would send [param c]: those of their side with nothing to do, of
## their rank or lower, none its patrols or promised reinforcements need, none that fly its cargo.
func free_pilots(c: Character, base: Ship) -> Array[Character]:
	var rules := c.faction.wing_rules
	var ladder := c.faction.get_ranks()
	var may_go := func(p: Character) -> bool:
		var rank := Console.rank_on(p, ladder)
		return p.faction and p.faction.top_faction == c.faction.top_faction \
				and rank >= 0 and rank <= c.rank and not p.wing in rules.kept_wings
	return EscortDuty.pilots_for(_galaxy, base, rules.pilots_for(c.rank, ladder), false, may_go)


## Whose money pays for [param c]'s wing.
func payer_of(c: Character) -> Account:
	var economy := _galaxy.state.economy
	return economy.wallet_of(c) if c.faction.wing_rules.leader_pays else economy.treasury(c.faction)


# Orders and members --------------------------------------------------------------

## Server: [param c] gives [param order] to their wing, or with [param pilot_id] to that one
## in it. Returns what to tell them.
func give_order(c: Character, order: int, pilot_id := 0) -> String:
	var w := led_by(c.pilot_id)
	if w == null:
		return "You lead no wing"
	if not order in Order.values():
		return "No such order"
	if pilot_id and not pilot_id in w.members:
		return "Not in your wing"
	for id in _players_in(w):
		if pilot_id == 0 or pilot_id == id:
			_tell(_who(id), "%s: %s" % [c.titled_name(),
					"form up on me" if order == Order.FORM_UP else "return to base"])
			w.orders[id] = order
	var wingman := _who(pilot_id) if pilot_id else null
	if order == Order.FORM_UP:  # What its NPCs do anyway, until there are other orders (slice 6).
		return "%s on you" % (wingman.titled_name() + " forms up" if wingman else "Your wing forms up")
	if pilot_id == 0:
		_end(w, "")
		return "Your wing returns to base"
	var held := order_of(w)
	if held and pilot_id in held.claims:
		w.remove(pilot_id)
		EscortDuty.drop(_galaxy, held, pilot_id)
	return "%s returns to base" % wingman.titled_name() if wingman else "Returning to base"


## Server: [param c] joins the wing of the player called [param leader_name], if that is of
## their side, their true one. Any other gets the answer there is for no wing at all: another
## would say who is under cover. Returns what to tell them.
func join(c: Character, leader_name: String) -> String:
	if led_by(c.pilot_id):
		return "You lead a wing yourself"
	if wing_of(c.pilot_id):
		return "Leave the wing you are in first"
	for w: LedWing in _galaxy.state.led_wings.values():
		var leader := _who(w.leader_pilot_id)
		if leader and String(leader.name).nocasecmp_to(leader_name) == 0 and _same_side(leader, c):
			w.members.append(c.pilot_id)
			_tell(leader, "%s joins your wing" % c.titled_name())
			return "You are in %s's wing" % leader.titled_name()
	return "No such wing for you to join"


## Server: [param c], a player in somebody's wing, leaves it. Returns what to tell them.
func leave(c: Character) -> String:
	var w := wing_of(c.pilot_id)
	if w == null:
		return "You are in nobody's wing"
	w.remove(c.pilot_id)
	_tell(_who(w.leader_pilot_id), "%s leaves your wing" % c.titled_name())
	return "You left the wing"


## The wing pilot [param pilot_id] leads, or null.
func led_by(pilot_id: int) -> LedWing:
	for w: LedWing in _galaxy.state.led_wings.values():
		if w.leader_pilot_id == pilot_id:
			return w
	return null


## The wing pilot [param pilot_id] flies in, not as its leader, or null.
func wing_of(pilot_id: int) -> LedWing:
	for w: LedWing in _galaxy.state.led_wings.values():
		if pilot_id in w.members:
			return w
	return null


## The LED_WING order [param w]'s NPC pilots hold, or null.
func order_of(w: LedWing) -> Objective:
	for o in _galaxy.state.objectives.all():
		if o.type == Objective.Type.LED_WING and o.params.get("wing_id") == w.id:
			return o
	return null


## Whether [param character] holds formation in a wing and so fights nobody (owner,
## 2026-12-31), until the combat orders of slice 6.
static func holds_fire(character: Character, galaxy: Galaxy) -> bool:
	var held := CrewOrders.held_claim(character, galaxy)
	return held != null and held.type == Objective.Type.LED_WING


# While it is out -----------------------------------------------------------------

## Server: looks after every wing, [param seconds] of game time after the last look: who is
## still in it, whether its leader is there, the wages, and whom it follows.
func check(seconds: float) -> void:
	for id: int in _news.keys():
		var back := _galaxy.zones.player_character(id)
		if back and back.current_ship and not back.is_queued_for_deletion():
			_tell(back, _news[id])
			_news.erase(id)
	for w: LedWing in _galaxy.state.led_wings.values():
		var leader := _who(w.leader_pilot_id)
		var base := EscortDuty.ship_anywhere(_galaxy, w.base_id)
		var order := order_of(w)
		_drop_the_gone(w, order, leader)
		var why := ""
		if order == null:
			why = "no pilots are left in it"
		elif base == null:
			why = "its base is gone"
		elif leader and leader.faction_id != w.faction_id:
			why = "you have changed sides"
		elif _away_too_long(w, leader, seconds):
			why = "you were away for 2 minutes"
		elif not _pay(w, order, seconds):
			why = "nobody pays its pilots"
		if why:
			_end(w, why)
		else:
			_follow(order, leader, base)


## Server: [param c]'s ship is being destroyed. Call before they respawn. A summoned wing
## goes home with its leader lost; the NPCs lost are off its order already (EscortDuty.lost).
func lost(c: Character) -> void:
	var w := led_by(c.pilot_id)
	if w:
		var why := c.current_ship.destroyed_by if c.current_ship else ""
		_end(w, "you lost your ship (%s)" % why if why else "you were shot down", c)


## A world continued from a save: orders whose wing isn't in it are called off, or their
## pilots would follow nobody for good.
func world_loaded() -> void:
	for o in _galaxy.state.objectives.all():
		if o.type == Objective.Type.LED_WING and not _galaxy.state.led_wings.has(int(o.params.get("wing_id", 0))):
			_send_home(o)


## The world ended.
func forget_world() -> void:
	_news.clear()
	_last_check = -CHECK_TICKS  # The next world may count from 0 again.


## Whether [param c] isn't there to lead: disconnected, docked, or aboard something they don't fly.
static func is_away(c: Character) -> bool:
	return c == null or c.current_ship == null or not c.player_connected or _is_aboard(c) or c.current_ship.is_docked()


## Whether [param c] is aboard a station or capital ship, and not at its helm.
static func _is_aboard(c: Character) -> bool:
	return Merit.is_aboard(c) and DockingPolicy.piloted_by(c) != c.current_ship


## Whom [param order]'s pilots fly beside: the ship [param leader] is in, or, with them aboard
## a station or carrier, that, which the wing waits outside. A ship is a new node each time it launches
## or jumps, so the order names its ID. Their way home ([param base]) is kept too: it may move.
func _follow(order: Objective, leader: Character, base: Ship) -> void:
	if leader == null or leader.current_ship == null:
		return  # Between two ships, or gone: check() counts them away.
	_watch_arm(leader.current_ship)
	var now := {
		"charge_id": leader.current_ship.ship_id,
		"aboard": _is_aboard(leader),
		"system": String(System.find_for(base).name),
	}
	for key: String in now:
		if order.params.get(key) != now[key]:
			if key == "charge_id":
				leader.current_ship.remove_meta(&"formation_swapped")  # An earlier escort's sides (Formation).
			_galaxy.state.objectives.set_params(order.id, now)
			return


## Its wing may come to a leader's [param ship] near the station whose arm launched it
## (EscortDuty.waits_at) once it has been clear of the arm. It stays so, or one stopped just there
## would drift back over the line and send them all off. Until it has been away: near the station
## again, it may mean to dock.
func _watch_arm(ship: Ship) -> void:
	if ship.left_arm_of == 0:
		return
	var station := EscortDuty.ship_anywhere(_galaxy, ship.left_arm_of)
	if station == null or not CargoRun.is_near(ship, station):
		ship.left_arm_of = 0
	elif BayApproach.is_clear_of_arm(station, ship):
		ship.is_past_arm = true


## Members who are no more: NPCs off the order (lost, or gone home damaged), players no longer in
## this world or on the leader's side.
func _drop_the_gone(w: LedWing, order: Objective, leader: Character) -> void:
	for id: int in w.members.duplicate():
		if order and id in order.claims:
			continue
		var c := _who(id)
		if c and c.is_player() and (leader == null or _same_side(leader, c)):
			continue
		w.remove(id)
		if leader:
			_tell(leader, "%s is out of your wing" % (c.titled_name() if c else "A pilot"))


func _away_too_long(w: LedWing, leader: Character, seconds: float) -> bool:
	if not is_away(leader):
		w.leader_away_seconds = 0.0
		return false
	w.leader_away_seconds += seconds
	return w.leader_away_seconds >= AWAY_SECONDS


## Pays the first wages of [param w]'s NPC pilots who have launched since the last look, counts to
## the next for all who had theirs, and pays those. False: the payer can't. Who had theirs is
## the order's "paid", saved with it.
func _pay(w: LedWing, order: Objective, seconds: float) -> bool:
	var paid: Array = order.params.get("paid", []).filter(func(id: int) -> bool: return id in order.claims)
	var due := 0
	if not order.params.has("paid"):
		w.seconds_to_pay = PAY_SECONDS  # Counted from the first launch.
	else:
		w.seconds_to_pay -= seconds
		if w.seconds_to_pay <= 0.0:
			w.seconds_to_pay += PAY_SECONDS
			due = paid.size()
	var launched := order.claims.filter(func(id: int) -> bool: return not id in paid and _is_out(_who(id)))
	if not launched.is_empty():
		_galaxy.state.objectives.set_params(order.id, {"paid": paid + launched})
	var side := _galaxy.factions.get_by_id(w.faction_id)
	var cost := (due + launched.size()) * (side.wing_rules.wage if side and side.wing_rules else 0)
	var payer := _galaxy.state.economy.ledger.get_account(w.payer_account_id)
	return cost == 0 or (payer != null and _galaxy.state.economy.ledger.sink(payer, cost, "wing pilots"))


## Whether NPC [param pilot] has launched: is in a small craft.
static func _is_out(pilot: Character) -> bool:
	return pilot != null and pilot.current_ship != null and not Merit.is_aboard(pilot)


## [param w] is over: its NPC pilots go home, and everyone in it is told [param why] ("": its
## leader ordered it). [param lost_leader]: told once they are back in a ship.
func _end(w: LedWing, why: String, lost_leader: Character = null) -> void:
	_galaxy.state.led_wings.erase(w.id)
	Log.log(["Wing ", w.id, " goes home: ", why if why else "ordered to"], Log.MessageType.INFO)
	if lost_leader:
		_news[lost_leader.get_player_id()] = "Your wing goes home: " + why
	elif why:
		_tell(_who(w.leader_pilot_id), "Your wing goes home: " + why)
	if why:
		for id in _players_in(w):
			_tell(_who(id), "The wing you are in goes home: it is over")
	var order := order_of(w)
	if order:
		_send_home(order)


## [param order]'s pilots go home, each as one that leaves an escort; the last closes it.
func _send_home(order: Objective) -> void:
	if order.claims.is_empty():
		_galaxy.state.objectives.cancel(order.id)
	for id: int in order.claims.duplicate():
		EscortDuty.drop(_galaxy, order, id)


func _players_in(w: LedWing) -> Array[int]:
	return w.members.filter(func(id: int) -> bool:
			var c := _who(id)
			return c != null and c.is_player())


func _who(pilot_id: int) -> Character:
	return _galaxy.zones.character_by_pilot_id(pilot_id)


static func _same_side(a: Character, b: Character) -> bool:
	return a.faction != null and b.faction != null and a.faction.top_faction == b.faction.top_faction


static func _count(pilots: int) -> String:
	return "%d pilot%s" % [pilots, "" if pilots == 1 else "s"]


## A line on [param c]'s HUD, wherever they are; nothing to an NPC, or nobody.
func _tell(c: Character, text: String) -> void:
	if c and c.is_player() and text:
		ShipLaunch.tell(c.current_ship, c, text)
