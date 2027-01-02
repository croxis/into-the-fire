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
##   leader as the charge (_follow). What they do beside that, and whom they fight, is what they were
##   told (LedWing.orders, WingDuty). One too damaged goes home whatever that is, as an escort does: the
##   order loses its claim, and check() notices.
## - An order about a ship ends when that is gone or out of sight (_look_for_targets): they cover the leader
##   then, who is told.
## - Players who joined hold no order: they are told what the leader wants and do as they like.
## - Wages are paid ahead, for PAY_SECONDS at a time, whole or not at all: a pilot's first as they
##   launch, so summoning a wing and sending it back from the hangar costs nothing, however often.
## - Rank is asked only at the summons: a demoted leader keeps the wing.
## - A wing on a mission (LedWing.objective_id) is the same but for who leads when its leader is lost, and
##   what ends it: WingMissions ([member missions]).
##
## Tests drive it with check().

## What a leader may order. Sent as numbers: new ones go at the end.
## Saved by name (WorldSave), so a name stays as it is.
enum Order { FORM_UP, RETURN_TO_BASE, ATTACK, ENGAGE_AT_WILL, COVER, HOLD_HERE }

## How far from their base (m) a leader in flight may summon a wing.
const RANGE := 50_000.0
const PAY_SECONDS := 300.0
## A leader disconnected or docked this long has the wing no more.
const AWAY_SECONDS := 120.0
const CHECK_TICKS := 30
## A target nobody on the side sees for this long (s) is gone: sensors lose one now and then for a moment.
const LOST_SECONDS := 5.0

var missions: WingMissions

var _galaxy: Galaxy
var _last_check := -CHECK_TICKS
## Player ID -> a line for whoever just lost their ship, for when they are back.
var _news: Dictionary[int, String] = {}


func _init(galaxy: Galaxy) -> void:
	name = "LedWings"
	_galaxy = galaxy
	missions = WingMissions.new(galaxy, self)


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
## [param target_id]: the ship to attack or cover; 0 to be covered themselves.
@rpc("any_peer", "call_local", "reliable")
func request_order(order: int, pilot_id: int, target_id := 0) -> void:
	var c := _sender()
	if c:
		_tell(c, give_order(c, order, pilot_id, target_id))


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
	var w := raise(c, base, free_pilots(c, base))
	if w == null:
		return "No wing: %s has no pilots free" % base.name
	var cost := w.members.size() * c.faction.wing_rules.wage
	return "%s from %s with you, %d cr every 5 minutes%s" % [_count(w.members.size()), base.name, cost,
			". Launch within 2 minutes" if is_away(c) else ""]


## [param c] leads [param pilots] from [param base] now, on mission [param objective_id] or summoned (0). Null
## for a summons nobody came to; a mission may be flown alone.
func raise(c: Character, base: Ship, pilots: Array[Character], objective_id := 0) -> LedWing:
	# An NPC who leads holds the order with its wing, as one who takes over does: last, so the others' places are
	# even on both sides.
	var order := _order_for(c, base, pilots if c.is_player() else pilots + ([c] as Array[Character])) if pilots else null
	if order == null and objective_id == 0:
		return null
	var w := LedWing.new()
	w.id = _galaxy.ids.next_led_wing()
	w.faction_id = c.faction_id
	w.base_id = base.ship_id
	w.objective_id = objective_id
	w.leader_pilot_id = c.pilot_id
	w.payer_account_id = payer_of(c).id
	_galaxy.state.led_wings[w.id] = w
	if order:
		w.members = order.claims.duplicate()
		w.members.erase(c.pilot_id)
		_galaxy.state.objectives.set_params(order.id, {"wing_id": w.id})
		_follow(w, order, c, base)
	Log.log([c.name, " leads ", w.members.size(), " pilots from ", base.name], Log.MessageType.INFO)
	return w


## The LED_WING order [param pilots] hold from now on, or null when none of them could take it.
func _order_for(c: Character, base: Ship, pilots: Array[Character]) -> Objective:
	var order := _galaxy.state.objectives.post(Objective.Type.LED_WING, c.pilot_id, base.faction_id, pilots.size(), {
		"anchor_ship_id": base.ship_id,
		"npcs_only": true,
		"places": pilots.map(func(p: Character) -> int: return p.pilot_id),
		"system": String(System.find_for(base).name),
	}, "Fly with %s" % c.name)
	EscortDuty.give_to(_galaxy, order, pilots)
	return null if order.is_closed() else order


## Why [param c] may not summon a wing now, or "".
func refusal(c: Character) -> String:
	var why := cant_lead(c)
	if why:
		return why
	var rules := c.faction.wing_rules
	var base := base_of(c)
	var pilots := free_pilots(c, base)
	if pilots.is_empty():
		return "%s has no pilots free" % base.name
	var cost := pilots.size() * rules.wage
	if payer_of(c).balance < cost:
		return "it costs %d cr, which %s" % [cost, "you don't have" if rules.leader_pays
				else c.faction.resource_name + " can't pay"]
	return ""


## Why [param c] may not lead a wing out of their home base now, summoned or on a mission, or "".
func cant_lead(c: Character) -> String:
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
		if c.is_player() and base.ready_room() and c.current_console != base.ready_room():
			return "ask from the ready room"
	elif is_away(c):
		return "ask from the ready room of %s, or in flight near it" % base.name
	elif System.find_for(c.current_ship) != System.find_for(base) \
			or c.current_ship.global_position.distance_to(base.global_position) > RANGE:
		return "you are more than %d km from %s" % [roundi(RANGE / 1000.0), base.name]
	elif EscortDuty.order_for(_galaxy, c.current_ship.ship_id):
		return "send your escort home first"  # They would fly in the same places.
	return ""


## The station or carrier whose air group [param c] is in, wherever it is, or null.
func base_of(c: Character) -> Ship:
	var base := EscortDuty.ship_anywhere(_galaxy, c.wing_carrier_id) if c.wing_carrier_id else null
	return base if base and base.has_launch_bays() and not Hostility.hostile(base.faction, c.faction, base) else null


## The NPC pilots [param base] would send [param c], [param most] of them (0: as many as their rank gets): those of their side with nothing to do, of
## their rank or lower, none its patrols or promised reinforcements need, none that fly its cargo.
func free_pilots(c: Character, base: Ship, most := 0) -> Array[Character]:
	var rules := c.faction.wing_rules
	var ladder := c.faction.get_ranks()
	var may_go := func(p: Character) -> bool:
		var rank := Console.rank_on(p, ladder)
		return p.faction and p.faction.top_faction == c.faction.top_faction \
				and rank >= 0 and rank <= c.rank and not p.wing in rules.kept_wings
	return EscortDuty.pilots_for(_galaxy, base, most if most else rules.pilots_for(c.rank, ladder), false, may_go)


## Whose money pays for [param c]'s wing.
func payer_of(c: Character) -> Account:
	var economy := _galaxy.state.economy
	return economy.wallet_of(c) if c.faction.wing_rules.leader_pays else economy.treasury(c.faction)


# Orders and members --------------------------------------------------------------

## Server: [param c] gives [param order] to their wing, or with [param pilot_id] to that one
## in it; [param target_id] as in request_order. Returns what to tell them.
func give_order(c: Character, order: int, pilot_id := 0, target_id := 0) -> String:
	var w := led_by(c.pilot_id)
	if w == null:
		return "You lead no wing"
	if not order in Order.values():
		return "No such order"
	if pilot_id and not pilot_id in w.members:
		return "Not in your wing"
	var target: Ship = null
	if order == Order.ATTACK or (order == Order.COVER and target_id):
		target = _target_of(c, target_id)
		var why := _cant_target(c, w, order, pilot_id, target)
		if why:
			return why
		if target == c.current_ship:
			target = null
	elif order == Order.HOLD_HERE:
		var why := _cant_hold(c)
		if why:
			return why
	var covered := missions.charge_for(w) if order == Order.COVER else null  # What an NPC leading an escort means by it.
	var wingman := _who(pilot_id) if pilot_id else null
	var who := wingman.titled_name() if wingman else "Your wing"
	for id in _players_in(w):
		if pilot_id == 0 or pilot_id == id:
			_tell(_who(id), "%s: %s" % [c.titled_name(), _said(order, target if target else covered, _who(id))])
	if order == Order.RETURN_TO_BASE:
		if pilot_id == 0:
			end(w, "")  # A mission is called off with it.
			return "Your wing returns to base"
		var held := order_of(w)
		if held and pilot_id in held.claims:
			w.remove(pilot_id)
			_galaxy.state.objectives.set_params(held.id, {"sent_home": int(held.params.get("sent_home", 0)) + 1})  # Not lost (WingLeader).
			EscortDuty.drop(_galaxy, held, pilot_id)
			return "%s returns to base" % who
	var where := System.find_for(c.current_ship) if c.current_ship else null
	if target:
		w.tell(pilot_id, WingOrder.about(order as Order, target, where))
	elif order == Order.HOLD_HERE:
		w.tell(pilot_id, WingOrder.hold_at(c.current_ship, where, EscortDuty.station_near(c.current_ship)))
	else:
		w.tell(pilot_id, WingOrder.of(order as Order))
	Log.log([c.name, " orders ", who, ": ", Order.find_key(order), " ", target.name if target else ""], Log.MessageType.INFO)
	match order:
		Order.ATTACK:
			return "%s attacks %s" % [who, target.name]
		Order.ENGAGE_AT_WILL:
			return "%s engages at will" % who
		Order.COVER:
			return "%s covers %s" % [who, String(target.name) if target else "you"]
		Order.HOLD_HERE:
			return "%s holds here" % who
		Order.RETURN_TO_BASE:
			return "%s returns to base" % who
	return "%s forms up on you" % who


## [param order] about [param target] in a leader's words, as [param to] may hear it: by name only if they
## know that ship themselves.
func _said(order: int, target: Ship, to: Character) -> String:
	var its_name := String(target.name) if target and knows(to, target) else "my target"
	match order:
		Order.ATTACK:
			return "attack " + its_name
		Order.ENGAGE_AT_WILL:
			return "engage at will"
		Order.COVER:
			return "cover " + (its_name if target else "me")
		Order.HOLD_HERE:
			return "hold here"
		Order.RETURN_TO_BASE:
			return "return to base"
	return "form up on me"


## [param pilot_id] of [param w] does as everybody was told again: an order of their own is over.
func rejoin(w: LedWing, pilot_id: int) -> void:
	w.orders.erase(pilot_id)


## The ship with [param target_id] as [param c] may name it: in their system, and theirs or seen by their
## side. The ID is a client's word: null for any other, whether there is such a ship or not.
func _target_of(c: Character, target_id: int) -> Ship:
	var ship := c.current_ship
	if ship and ship.ship_id == target_id:
		return ship
	for seen in Engagement.seen_by_side(c, _galaxy, false) if ship else ([] as Array[Ship]):
		if seen.ship_id == target_id and System.find_for(seen) == System.find_for(ship):
			return seen
	return null


## Why [param c] may not have [param target] attacked or covered, or "". Judged by what they take it for
## (Hostility.hostile_to), as their HUD shows it: a Raider under cover reads as any friend.
func _cant_target(c: Character, w: LedWing, order: int, pilot_id: int, target: Ship) -> String:
	if target == null:
		return "No contact with that target"
	var hostile := Hostility.hostile_to(c, target, System.find_for(target).arena)
	if order == Order.ATTACK:
		return "" if hostile else "%s is not hostile" % target.name
	if hostile:
		return "%s is hostile" % target.name
	for crew in target.get_crew():
		if crew.pilot_id == pilot_id:
			return "That is their own ship"
		# Two who covered each other would each follow the other, going nowhere or for good.
		if pilot_id and crew.pilot_id in w.members and not crew.is_player() and WingDuty.covered_by(crew, _galaxy, w.given_to(crew.pilot_id)):
			return "%s covers somebody already" % crew.titled_name()
	return ""


## Why [param c]'s wing can't hold where they are, or "".
func _cant_hold(c: Character) -> String:
	if c.current_ship == null or _is_aboard(c) or c.current_ship.is_docked():
		return "Hold where? You must be out flying"
	if System.find_for(c.current_ship) == _galaxy.zones.hyperspace():
		return "Nobody can hold a place in hyperspace"  # The currents carry everything off.
	return ""


## Whether [param c], a player, knows of [param ship]: aboard it, or in their side's sight.
func knows(c: Character, ship: Ship) -> bool:
	return c != null and (c.current_ship == ship or ship in Engagement.seen_by_side(c, _galaxy, false))


## Looks again for the ships [param w]'s orders are about. One gone, out of the side's sight for LOST_SECONDS,
## in another system, or hostile no more (or now), ends its order: those it was for cover [param leader].
func _look_for_targets(w: LedWing, leader: Character, seconds: float) -> void:
	var gone: Dictionary[String, Array] = {}
	for key: int in w.orders.keys():
		var given := w.orders[key]
		if not given.has_target():
			continue
		var ids := w.told_by(key)
		var target := _find_target(given, ids.map(_who) + [leader])
		given.seen = target != null
		if given.seen:
			given.lost_seconds = 0.0
			given.target_name = String(target.name)
			continue
		given.lost_seconds += seconds
		if given.lost_seconds < LOST_SECONDS:
			continue
		w.tell_one(key, WingOrder.of(Order.COVER))
		var its_name := given.target_name if given.target_name else "The target"
		var who := _who(key) if key else null
		gone.get_or_add(its_name, []).append(who.titled_name() if who else "your wing")
		for id in ids:
			var c := _who(id)
			if c and c.is_player() and leader:
				_tell(c, "%s: cover me" % leader.titled_name())
	var lines := PackedStringArray()
	for its_name in gone:
		lines.append("%s is gone: %s cover%s you" % [its_name, ", ".join(gone[its_name]), "s" if gone[its_name].size() == 1 else ""])
	if lines:
		_tell(leader, ". ".join(lines))


## The ship [param given] is about if any of [param those] sees it in its system, still what the order
## takes it for; an attack only with one of them there to carry it out, or to be followed there.
func _find_target(given: WingOrder, those: Array) -> Ship:
	var ship := CrewOrders.ship_by_id(_galaxy, given.system, given.target_id)
	if ship == null:
		return null
	var where := System.find_for(ship)
	for c: Character in those:
		if c == null or c.current_ship == null or c.is_queued_for_deletion():
			continue
		if given.kind == Order.ATTACK and System.find_for(c.current_ship) != where:
			continue
		if Hostility.hostile_to(c, ship, where.arena) == (given.kind == Order.ATTACK) \
				and (ship == c.current_ship or ship in Engagement.seen_by_side(c, _galaxy, not c.is_player())):
			return ship
	return null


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
			var why := add(c, w)
			return "You can't join: " + why if why else "You are in %s's wing" % leader.titled_name()
	return "No such wing for you to join"


## The player [param c] flies in [param w] from now on, and on its mission. Returns why not, or "".
func add(c: Character, w: LedWing) -> String:
	if led_by(c.pilot_id) or wing_of(c.pilot_id):
		return "leave the wing you are in first"
	var mission := missions.of(w)
	var why := missions._cant_take(c, mission) if mission else ""
	if mission and why == "":
		why = missions._claim(c, mission)
	if why:
		return why
	w.members.append(c.pilot_id)
	_tell(_who(w.leader_pilot_id), "%s joins your wing" % c.titled_name())
	return ""


## Server: [param c], a player in somebody's wing, leaves it. Returns what to tell them.
func leave(c: Character) -> String:
	var w := wing_of(c.pilot_id)
	if w == null:
		return "You are in nobody's wing"
	w.remove(c.pilot_id)
	missions.left(w, c.pilot_id)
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


# While it is out -----------------------------------------------------------------

## Server: looks after every wing, [param seconds] of game time after the last look: who is
## still in it, whether its leader is there, the wages, and whom it follows.
func check(seconds: float) -> void:
	for id: int in _news.keys():
		var back := _galaxy.zones.player_character(id)
		if back and back.current_ship and not back.is_queued_for_deletion():
			_tell(back, _news[id])
			_news.erase(id)
	missions.withdraw_stale()
	for w: LedWing in _galaxy.state.led_wings.values():
		var leader := _who(w.leader_pilot_id)
		var base := EscortDuty.ship_anywhere(_galaxy, w.base_id)
		var order := order_of(w)
		_drop_the_gone(w, order, leader)
		var why := ""
		if base == null:
			why = "its base is gone"
		elif w.objective_id:
			why = missions.check(w, seconds)
			if not _galaxy.state.led_wings.has(w.id):
				continue  # Completed.
			leader = _who(w.leader_pilot_id)
			if why == "" and order and not _pay(w, order, seconds):
				why = "nobody pays its pilots"
		elif order == null:
			why = "no pilots are left in it"
		elif leader and leader.faction_id != w.faction_id:
			why = "you have changed sides"
		elif _away_too_long(w, leader, seconds):
			why = "you were away for 2 minutes"
		elif not _pay(w, order, seconds):
			why = "nobody pays its pilots"
		if why:
			end(w, why)
		else:
			_follow(w, order, leader, base)
			_look_for_targets(w, leader, seconds)


## Server: [param c]'s ship is being destroyed. Call before they respawn. A summoned wing
## goes home with its leader lost, and one on a mission gets another if it can; the NPCs lost are off its
## order already (EscortDuty.lost).
func lost(c: Character) -> void:
	var w := led_by(c.pilot_id)
	if w and w.objective_id and missions.hand_over(w, c, true, true):
		if c.is_player():
			_news[c.get_player_id()] = "%s leads the wing now" % _who(w.leader_pilot_id).titled_name()
	elif w:
		var why := c.current_ship.destroyed_by if c.current_ship else ""
		end(w, "you lost your ship (%s)" % why if why else "you were shot down", c)


## A world continued from a save: orders whose wing isn't in it are called off, or their
## pilots would follow nobody for good. So is a mission somebody led, without its wing.
func world_loaded() -> void:
	for o in _galaxy.state.objectives.all():
		if o.type == Objective.Type.LED_WING and not _galaxy.state.led_wings.has(int(o.params.get("wing_id", 0))):
			_send_home(o)
		elif o.type == Objective.Type.WING_MISSION and o.is_led() and missions.wing_on(o) == null:
			_galaxy.state.objectives.cancel(o.id)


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
## With an NPC leading an escort, the cargo ship (WingMissions.charge_for).
func _follow(w: LedWing, order: Objective, leader: Character, base: Ship) -> void:
	if order == null or leader == null or leader.current_ship == null:
		return  # Between two ships, or gone: check() counts them away.
	_watch_arm(leader.current_ship)
	var charge := missions.charge_for(w)
	var now := {
		"charge_id": charge.ship_id if charge else leader.current_ship.ship_id,
		"aboard": _is_aboard(leader) and charge == null,
		"system": String(System.find_for(base).name),
	}
	for key: String in now:
		if order.params.get(key) != now[key]:
			if key == "charge_id":
				(charge if charge else leader.current_ship).remove_meta(&"formation_swapped")  # An earlier escort's sides (Formation).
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
		missions.left(w, id)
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
func end(w: LedWing, why: String, lost_leader: Character = null) -> void:
	_galaxy.state.led_wings.erase(w.id)
	var mission := missions.of(w)
	if mission:
		missions.call_off(mission)  # One completed has left the board.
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


## Whether [param c] is of the side whose [param w] is.
func _is_of_side(w: LedWing, c: Character) -> bool:
	var side := _galaxy.factions.get_by_id(w.faction_id)
	return side != null and c.faction != null and side.top_faction == c.faction.top_faction


static func _same_side(a: Character, b: Character) -> bool:
	return a.faction != null and b.faction != null and a.faction.top_faction == b.faction.top_faction


static func _count(pilots: int) -> String:
	return "%d pilot%s" % [pilots, "" if pilots == 1 else "s"]


## A line on [param c]'s HUD, wherever they are; nothing to an NPC, or nobody.
func _tell(c: Character, text: String) -> void:
	if c and c.is_player() and text:
		ShipLaunch.tell(c.current_ship, c, text)
