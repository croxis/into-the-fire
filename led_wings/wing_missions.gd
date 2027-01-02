class_name WingMissions
extends RefCounted
## Server: wing missions (#116; documentation/wing_leaders.md, owner, 2026-12-30): what a base offers, who
## leads and joins, what it pays, and who leads once the leader is lost. LedWings has one
## (LedWings.missions) and runs it from its own check().
##
## - A mission is a WING_MISSION on the objective board, claimed by the players in it. Its NPC pilots
##   hold the wing's LED_WING order, as in a summoned wing, so every order works alike. The wing knows its
##   mission (LedWing.objective_id).
## - Offered by a base's commander (keep_offered): a patrol while the threat is raised, an escort for each
##   cargo ship of its own that leaves. Nobody has taken it: withdrawn when its reason is gone.
## - Whoever takes it first leads: a player based there, of a rank that may lead (WingRules). From then on
##   it is open to every player of the side, of any rank, to join.
## - An NPC wing commander (Character.wing_commander) leads one no player took within NPCS_AFTER seconds, while
##   hostiles are remembered (take_as_npc; #117). It claims only the LED_WING order, as its pilots do: the
##   mission's claims stay the players'. How it leads: WingLeader.
## - Its time counts from when its leader is first out flying, in the order's params as ticks, which a save keeps.
## - Players are paid as an NPC pilot is, but behind, for each PAY_SECONDS they are still out at the end
##   of, and were in for at least half of: paid ahead, joining and leaving over and over would empty a treasury.
## - Merit, once it is completed, goes to those with it then who joined in the first half of its time. The
##   leader's part is split by how long each led, flying (LedWing.led), whether or not they are still out;
##   only whoever leads at the end must be with it. An NPC's part is nobody's.

const PATROL := "patrol"
const ESCORT := "escort"

const PATROL_MINUTES := 10
## Places for players: more than a server holds (as CommanderPatrol.PLAYER_SLOTS), so it is never full.
const SLOTS := CommanderPatrol.PLAYER_SLOTS
## How near the cargo ship (m) somebody is with it as it docks. Wider than an escort's leash: they wait
## off the station, or chase off the last of a raid.
const WITH_CHARGE := 20_000.0
## How long an offer is left to the players (s; owner, 2026-12-30): sooner than other missions
## (CrewOrders.PLAYERS_FIRST_SECONDS), or the wing commanders would be out on those.
const NPCS_AFTER := 25.0

var _galaxy: Galaxy
var _wings: LedWings


func _init(galaxy: Galaxy, wings: LedWings) -> void:
	_galaxy = galaxy
	_wings = wings


static func is_kind(o: Objective, kind: String) -> bool:
	return o.type == Objective.Type.WING_MISSION and o.params.get("kind") == kind


# What is offered -------------------------------------------------------------------

## Keeps what [param base] offers now posted: one patrol while it is threatened, and an escort for a cargo
## ship that has just left, one at a time and each ship once. Its commander calls this (PostWingMissions).
static func keep_offered(galaxy: Galaxy, base: Ship) -> void:
	if _lead_rank(galaxy, base) == "":
		return
	if CommanderPatrol.is_threatened(base) and _of_base(galaxy, base, PATROL).is_empty():
		offer_patrol(galaxy, base)
	if _of_base(galaxy, base, ESCORT).any(func(o: Objective) -> bool: return not o.is_led()):
		return
	for run in CommanderCargo.runs_of(galaxy, base):
		if not run.params.get("wing_offered", false) and _leaving(galaxy, base, run) != null:
			offer_escort(galaxy, base, run)
			return


## Offers a patrol of [param minutes] round [param base]. [param standing]: even while nothing threatens it
## (the host's console). Null if its side flies none.
static func offer_patrol(galaxy: Galaxy, base: Ship, minutes := PATROL_MINUTES, standing := false) -> Objective:
	var doctrine := base.faction.get_doctrine() if base.faction else null
	return _offer(galaxy, base, {
		"kind": PATROL,
		"route": PatrolRoute.pick(base, doctrine.patrol_radius if doctrine else 20_000.0),
		"minutes": minutes,
		"standing": standing,
	}, "Wing patrol round %s" % base.name)


## Offers an escort for the ship on [param run], out of [param base]. Null if its side flies none, it is gone,
## or it has one.
static func offer_escort(galaxy: Galaxy, base: Ship, run: Objective) -> Objective:
	var ship := _leaving(galaxy, base, run)
	if ship == null or galaxy.state.objectives.all().any(func(o: Objective) -> bool:
			return is_kind(o, ESCORT) and int(o.params.charge_id) == ship.ship_id):
		return null
	var bound_for := CargoRun.next_station(galaxy, run)
	galaxy.state.objectives.set_params(run.id, {"wing_offered": true})
	return _offer(galaxy, base, {"kind": ESCORT, "charge_id": ship.ship_id},
			"Wing escort: %s to %s" % [ship.name, bound_for.name])


static func _offer(galaxy: Galaxy, base: Ship, params: Dictionary, text: String) -> Objective:
	var rank := _lead_rank(galaxy, base)
	if rank == "":
		return null
	params.merge({
		"anchor_ship_id": base.ship_id,
		"system": String(System.find_for(base).name),
		"players_only": true,
		"min_rank": rank,
	})
	# Issued by the world, as the players' patrol is: it outlives its commander.
	var o := galaxy.state.objectives.post(Objective.Type.WING_MISSION, 0, base.faction_id, SLOTS, params, text)
	Log.log([base.name, " offers ", o, ": ", text], Log.MessageType.INFO)
	return o


## The lowest rank, by name, that may lead a mission from [param base]; "" where nobody flies any. A
## base whose own faction has no wings (the Jovian stations) goes by the one of its side that has.
static func _lead_rank(galaxy: Galaxy, base: Ship) -> String:
	if base.faction == null or not base.has_launch_bays() or System.find_for(base) == null:
		return ""
	for f: Faction in [base.faction] + galaxy.factions.all():
		if f.top_faction == base.faction.top_faction and f.wing_rules and f.wing_rules.mission_pilots > 0:
			return f.wing_rules.first_rank(f.get_ranks())
	return ""


static func _of_base(galaxy: Galaxy, base: Ship, kind: String) -> Array[Objective]:
	return galaxy.state.objectives.all().filter(func(o: Objective) -> bool:
			return is_kind(o, kind) and o.params.get("anchor_ship_id") == base.ship_id)


## The ship on [param run] while it is out flying in [param base]'s system, bound for somewhere else, and not
## yet on its way into a vortex; null otherwise.
static func _leaving(galaxy: Galaxy, base: Ship, run: Objective) -> Ship:
	var craft_id := int(run.params.get("craft_id", 0))
	var bound_for := CargoRun.next_station(galaxy, run)
	if craft_id == 0 or bound_for == null or bound_for == base:
		return null
	var ship := CrewOrders.ship_by_id(galaxy, String(System.find_for(base).name), craft_id)
	return ship if ship and ship.rides.entry == null and not ship.is_docked() else null


## Takes back what nobody leads and there is no reason for any more.
func withdraw_stale() -> void:
	for o in _galaxy.state.objectives.all():
		if o.type != Objective.Type.WING_MISSION or o.is_led():
			continue
		var base := _base_of(o)
		var wanted := base != null
		if wanted and is_kind(o, PATROL):
			wanted = o.params.get("standing", false) or CommanderPatrol.is_threatened(base)
		elif wanted:
			var run := _run_of(o)
			wanted = run != null and _leaving(_galaxy, base, run) != null
		if not wanted:
			_galaxy.state.objectives.cancel(o.id)


# Taking one ------------------------------------------------------------------------

## The player [param c] asks for [param mission]: to lead it if nobody does yet, else to join. Returns why
## not, or "". Who asks comes from the connection (WorldReplicator.claim_for_peer).
func take(c: Character, mission: Objective) -> String:
	var why := _cant_take(c, mission)
	if why == "":
		why = _join(c, mission) if mission.is_led() else _lead(c, mission)
	return why


## Whether [param c] is of the side [param mission] is for, by their true faction. Anybody else must hear what
## they would for one that isn't there, or the answer tells them it is.
func is_for(c: Character, mission: Objective) -> bool:
	var side := _galaxy.factions.get_by_id(mission.faction_id)
	return side != null and c.faction != null and c.faction.top_faction == side.top_faction


func _cant_take(c: Character, mission: Objective) -> String:
	if mission == null or mission.is_closed() or not is_for(c, mission):
		return "that mission is over"
	if not _galaxy.state.objectives.claimed_by(c.pilot_id).is_empty():
		return "you already have an objective"
	if PatrolShifts.waits_for_docking(mission) and _galaxy.patrol_shifts.must_dock(c):
		return "dock before you take another patrol"
	return ""


func _lead(c: Character, mission: Objective) -> String:
	var rules := c.faction.wing_rules if c.faction else null
	if rules == null or rules.mission_pilots < 1:
		return "your side flies none"
	var why := _wings.cant_lead(c)
	if why:
		return why
	var base := _base_of(mission)
	if base == null or _wings.base_of(c) != base:
		return "only for pilots based there"
	if is_kind(mission, ESCORT) and _charge_of(mission) == null:
		return "its cargo ship is gone"
	var pilots := _wings.free_pilots(c, base, rules.mission_pilots)
	# Everyone's first 5 minutes, the leader's too, or it would only be called off then.
	var cost := (pilots.size() + 1) * rules.wage
	var payer := _wings.payer_of(c)
	if payer.balance < cost:
		return "it costs %d cr, which %s can't pay" % [cost, c.faction.resource_name]
	why = _claim(c, mission)
	if why:
		return why
	var w := _wings.raise(c, base, pilots, mission.id)
	_set_leader(mission, c)
	_wings._tell(c, "You lead it, with %s from %s%s" % [LedWings._count(w.members.size()), base.name,
			". Launch within 2 minutes" if LedWings.is_away(c) else ""])
	return ""


## The NPC wing commander [param c] takes a mission its base has offered for NPCS_AFTER and leads it: one of
## the cargo ships first, which won't wait. True when it does. Off the base's patrol too, whose place somebody
## else takes: it may be the only one of the rank.
func take_as_npc(c: Character) -> bool:
	if not c.wing_commander or c.is_player():
		return false
	var board := _galaxy.state.objectives
	for kind: String in [ESCORT, PATROL]:
		for mission in board.all():
			if not is_kind(mission, kind) or mission.is_led() \
					or mission.params.get("anchor_ship_id") != c.wing_carrier_id \
					or NetworkTime.tick - mission.posted_tick < NPCS_AFTER * NetworkTime.tickrate:
				continue
			var base := _base_of(mission)
			if base == null or not _is_for_npcs(mission, base):
				continue
			var pilots := _pilots_for_npc(c, base)
			if pilots.is_empty():
				return false
			board.release_all(c.pilot_id)
			var w := _wings.raise(c, base, pilots, mission.id)
			_give_first_order(w, mission)
			_set_leader(mission, c)
			Log.log([c.name, " took ", mission], Log.MessageType.INFO)
			return true
	return false


## Whether NPCs fly [param mission] from [param base] now: only while hostiles are remembered, there or on the
## cargo ship's way, and not beside ordinary escorts.
func _is_for_npcs(mission: Objective, base: Ship) -> bool:
	if is_kind(mission, PATROL):
		return CommanderPatrol.is_threatened(base)
	var run := _run_of(mission)
	return run != null and _leaving(_galaxy, base, run) != null \
			and EscortDuty.order_for(_galaxy, int(mission.params.charge_id)) == null \
			and (CommanderPatrol.is_threatened(base)
			or CommanderEscort.is_threatened(_galaxy, base.faction, System.find_for(base), run))


## Who would fly with the NPC [param c] from [param base] if it led a mission now; nobody if it can't: it is busy, fighting,
## hurt or too low in rank, nobody is free, or the treasury can't pay everyone's first 5 minutes.
func _pilots_for_npc(c: Character, base: Ship) -> Array[Character]:
	var nobody: Array[Character] = []
	var rules := c.faction.wing_rules if c.faction else null
	var board := _galaxy.state.objectives
	if rules == null or rules.mission_pilots < 1 or not c.on_duty or not board.assigned_to(c.pilot_id).is_empty() \
			or board.claimed_by(c.pilot_id).any(func(o: Objective) -> bool: return o.type != Objective.Type.PATROL) \
			or _wings.cant_lead(c) or _wings.base_of(c) != base or WingLeader._is_badly_hit(c.current_ship) \
			or c.ai_pilot.is_engaging():  # Its tree gets to no missions meanwhile, and a cargo ship won't wait.
		return nobody
	# One more than go: either the commander is one of those free, or the patrol it leaves needs one. Of those
	# free only the number counts, so it may be one of them without being in the list.
	var pilots := _wings.free_pilots(c, base, rules.mission_pilots + 1)
	if c in pilots:
		pilots.erase(c)
	elif pilots:
		pilots.pop_back()
	if _wings.payer_of(c).balance < (pilots.size() + 1) * rules.wage:
		return nobody
	return pilots


## Whether a wing led by an NPC goes with the cargo ship on [param run] out of [param base], and not two ordinary
## fighters (owner, 2027-01-01): it has one, or a wing commander could lead one now, whom its offer, made here
## if need be, waits for. Not once its wing was called off: then the pair goes.
func sends_wing(base: Ship, run: Objective) -> bool:
	var mission: Objective = null
	for o in _galaxy.state.objectives.all():
		if is_kind(o, ESCORT) and int(o.params.charge_id) == int(run.params.craft_id):
			mission = o
	if mission and mission.is_led():
		return true
	if not _galaxy.zones.characters().any(func(c: Character) -> bool:
			return c.wing_commander and c.wing_carrier_id == base.ship_id and not c.is_player() \
					and not c.is_queued_for_deletion() and not _pilots_for_npc(c, base).is_empty()):
		return false
	if mission:
		return true
	if run.params.get("wing_offered", false) \
			or _of_base(_galaxy, base, ESCORT).any(func(o: Objective) -> bool: return not o.is_led()):
		return false  # One offer at a time (keep_offered).
	return offer_escort(_galaxy, base, run) != null


func _join(c: Character, mission: Objective) -> String:
	var w := wing_on(mission)
	if w == null:
		return "that mission is over"
	return _wings.add(c, w)


## [param c] holds [param mission] now, and has since this tick.
func _claim(c: Character, mission: Objective) -> String:
	var why := _galaxy.state.objectives.claim(mission.id, c.pilot_id, c.faction, _galaxy.factions, c.wing_carrier_id, true)
	if why == "":
		var players: Array = mission.params.get("players", []).duplicate()
		var since: Array = mission.params.get("since", []).duplicate()
		players.append(c.pilot_id)
		since.append(NetworkTime.tick)
		_galaxy.state.objectives.set_params(mission.id, {"players": players, "since": since})
		Log.log([c.name, " took ", mission], Log.MessageType.INFO)
	return why


## Player [param pilot_id] is out of [param w] for good: its mission isn't theirs any more, nor when they joined.
func left(w: LedWing, pilot_id: int) -> void:
	var mission := of(w)
	if mission == null:
		return
	_galaxy.state.objectives.release(mission.id, pilot_id)
	var at: int = mission.params.get("players", []).find(pilot_id)
	if at >= 0:
		var players: Array = mission.params.players.duplicate()
		var since: Array = mission.params.since.duplicate()
		players.remove_at(at)
		since.remove_at(at)
		_galaxy.state.objectives.set_params(mission.id, {"players": players, "since": since})


## The player [param c] gives [param mission] up. Its leader hands over at once, to a pilot still aboard the base if
## nobody is out yet.
func drop(c: Character, mission: Objective) -> void:
	var w := wing_on(mission)
	if w and w.leader_pilot_id == c.pilot_id:
		left(w, c.pilot_id)
		if not hand_over(w, c, false, true):
			_wings.end(w, "nobody is left to lead it")
	elif w and c.pilot_id in w.members:
		_wings.leave(c)
	else:
		_galaxy.state.objectives.release(mission.id, c.pilot_id)


## The mission [param w] flies, or null for a summoned wing.
func of(w: LedWing) -> Objective:
	return _galaxy.state.objectives.get_objective(w.objective_id) if w.objective_id else null


## The wing that flies [param mission], or null.
func wing_on(mission: Objective) -> LedWing:
	for w: LedWing in _galaxy.state.led_wings.values():
		if w.objective_id == mission.id:
			return w
	return null


func _base_of(mission: Objective) -> Ship:
	return CrewOrders.ship_by_id(_galaxy, mission.params.get("system", ""), mission.params.get("anchor_ship_id", 0))


## The cargo ship of escort [param mission], out in any system, or null.
func _charge_of(mission: Objective) -> Ship:
	return EscortDuty.ship_anywhere(_galaxy, mission.params.get("charge_id", 0))


## The cargo run of escort [param mission]'s ship, or null once it is over.
func _run_of(mission: Objective) -> Objective:
	for o in _galaxy.state.objectives.all():
		if o.type == Objective.Type.CARGO_RUN and int(o.params.get("craft_id", 0)) == int(mission.params.get("charge_id", 0)):
			return o
	return null


# While it is flown -----------------------------------------------------------------

## Looks after [param w]'s mission, [param seconds] after the last look: who leads, its time and the
## players' pay. Returns why it has failed, or "". A mission completed here has ended its wing.
func check(w: LedWing, seconds: float) -> String:
	var mission := of(w)
	if mission == null:
		return "its mission is off"
	_keep_claims(w, mission)
	var why := _keep_led(w, seconds)
	if why:
		return why
	_count_pilots(w, mission)
	var leader := _wings._who(w.leader_pilot_id)
	if not LedWings.is_away(leader):
		if not mission.params.has("started"):
			_start(w, mission, seconds)
		w.led[w.leader_pilot_id] = w.led.get(w.leader_pilot_id, 0.0) + seconds
	if is_kind(mission, ESCORT) and _run_of(mission) == null:
		return "its cargo ship is gone"
	var paid := _pay_players(w, mission)
	if mission.params.has("ends") and NetworkTime.tick >= int(mission.params.ends):
		_complete(w, mission)
		return ""
	return "" if paid else "nobody pays its pilots"


## [param mission]'s time begins: its NPCs' 5 minutes too, those out already having had their first wage. From
## their own launch a third one fell due just before the end of a patrol. [param seconds]: what LedWings takes
## off for this look, which is before the start.
func _start(w: LedWing, mission: Objective, seconds: float) -> void:
	w.seconds_to_pay = LedWings.PAY_SECONDS + seconds
	var now := {"started": NetworkTime.tick}
	if is_kind(mission, PATROL):
		now["ends"] = NetworkTime.tick + int(mission.params.get("minutes", PATROL_MINUTES)) * 60 * NetworkTime.tickrate
	_galaxy.state.objectives.set_params(mission.id, now)


## What is left of [param mission]'s time (s), rounded up; -1: not counting, or it has no end set.
static func seconds_left(mission: Objective) -> int:
	return maxi(0, ceili(float(int(mission.params.ends) - NetworkTime.tick) / NetworkTime.tickrate)) \
			if mission.params.has("ends") else -1


## A player who disconnects lets go of every objective (Character.pilot_disconnected). Back within
## the mission, it is theirs again, unless they took something else.
func _keep_claims(w: LedWing, mission: Objective) -> void:
	for id: int in [w.leader_pilot_id] + w.members:
		var c := _wings._who(id)
		if c == null or not c.is_player() or not c.player_connected or id in mission.claims:
			continue
		if _galaxy.state.objectives.claimed_by(id).is_empty():
			_galaxy.state.objectives.claim(mission.id, id, c.faction, _galaxy.factions, c.wing_carrier_id, true)


## Pays the players out flying for each PAY_SECONDS gone by. False: the payer can't.
func _pay_players(w: LedWing, mission: Objective) -> bool:
	if not mission.params.has("started"):
		return true
	@warning_ignore("integer_division")
	var due := (NetworkTime.tick - int(mission.params.started)) / (roundi(LedWings.PAY_SECONDS) * NetworkTime.tickrate)
	if due <= int(mission.params.get("paid_for", 0)):
		return true
	_galaxy.state.objectives.set_params(mission.id, {"paid_for": due})
	var side := _galaxy.factions.get_by_id(w.faction_id)
	var wage := side.wing_rules.wage if side and side.wing_rules else 0
	var joined_by := NetworkTime.tick - roundi(LedWings.PAY_SECONDS / 2.0) * NetworkTime.tickrate
	var out := _players_in(w).filter(func(c: Character) -> bool:
			var at: int = mission.params.players.find(c.pilot_id)
			return at >= 0 and int(mission.params.since[at]) <= joined_by and not LedWings.is_away(c) and not c.ai_flies)
	var ledger := _galaxy.state.economy.ledger
	var payer := ledger.get_account(w.payer_account_id)
	if wage == 0 or out.is_empty():
		return true
	if payer == null or payer.balance < wage * out.size():
		for c: Character in out:
			_wings._tell(c, "%s can't pay your %d cr" % [side.resource_name, wage])
		return false
	for c: Character in out:
		ledger.transfer(payer, _galaxy.state.economy.wallet_of(c), wage, "wing mission")
		_wings._tell(c, "%d cr for 5 minutes on the mission" % wage)
	return true


# Its end ---------------------------------------------------------------------------

## [param mission]'s wing goes home before it is completed. An escort that never set out may be offered again.
func call_off(mission: Objective) -> void:
	var run := _run_of(mission) if is_kind(mission, ESCORT) and not mission.params.has("started") else null
	if run:
		_galaxy.state.objectives.set_params(run.id, {"wing_offered": false})
	_galaxy.state.objectives.cancel(mission.id)


## [param ship] docked at [param station], still with its ID (DockingPolicy.bring_aboard): an escort of it is
## over. Back where it set out from it got nowhere, so that earns no merit; any other station will do.
func docked(ship: Ship, station: Ship) -> void:
	for w: LedWing in _galaxy.state.led_wings.values():
		var mission := of(w)
		if mission and is_kind(mission, ESCORT) and int(mission.params.charge_id) == ship.ship_id:
			if not mission.params.has("started"):
				_wings.end(w, "its cargo ship docked before you set out")
			elif station.ship_id == int(mission.params.anchor_ship_id):
				_wings.end(w, "its cargo ship turned back")
			else:
				_complete(w, mission, ship)


## [param ship] is being destroyed (SpawnService): an escort of it has failed.
func lost(ship: Ship) -> void:
	for w: LedWing in _galaxy.state.led_wings.values():
		var mission := of(w)
		if mission and is_kind(mission, ESCORT) and int(mission.params.charge_id) == ship.ship_id:
			_wings.end(w, "%s was destroyed" % ship.name)


## [param mission] is done: merit for those who flew it, and everyone goes home. [param charge]: the ship
## an escort brought in.
func _complete(w: LedWing, mission: Objective, charge: Ship = null) -> void:
	var led := 0.0
	for id in w.led:
		led += w.led[id]
	for c in _players_in(w):
		var rules := c.faction.merit_rules if c.faction else null
		if rules:
			var points := float(rules.mission) if _flew_it(c, mission, charge) else 0.0
			if led > 0.0 and (c.pilot_id != w.leader_pilot_id or _is_with(c, mission, charge)):
				points += rules.mission_leader * w.led.get(c.pilot_id, 0.0) / led
			_galaxy.merit.award(c.get_player_id(), c.faction, points)
		if is_kind(mission, PATROL):
			_galaxy.patrol_shifts.patrol_flown(c.pilot_id)
		_wings._tell(c, "%s: completed%s" % [mission.description,
				". Dock to take another" if is_kind(mission, PATROL) else ""])
	Log.log(["Completed: ", mission], Log.MessageType.INFO)
	_galaxy.state.objectives.complete(mission.id)
	_wings.end(w, "")


## Whether [param c] is with [param mission] as it ends, and joined in the first half of its time.
func _flew_it(c: Character, mission: Objective, charge: Ship) -> bool:
	var at: int = mission.params.get("players", []).find(c.pilot_id)
	return at >= 0 and _is_with(c, mission, charge) and (NetworkTime.tick - int(mission.params.since[at])) * 2 \
			>= NetworkTime.tick - int(mission.params.started)


## Whether [param c] is out flying near [param mission]'s base, or the cargo ship [param charge].
func _is_with(c: Character, mission: Objective, charge: Ship) -> bool:
	if LedWings.is_away(c) or c.ai_flies:
		return false
	var near := charge if charge else _base_of(mission)
	return near != null and System.find_for(near) == System.find_for(c.current_ship) \
			and near.global_position.distance_to(c.current_ship.global_position) <= (WITH_CHARGE if charge else LedWings.RANGE)


# Who leads -------------------------------------------------------------------------

## Whether NPC [param c] leads a patrol: it flies the route itself, its wing beside it.
func leads_patrol(c: Character) -> bool:
	var w := _wings.led_by(c.pilot_id)
	var mission := of(w) if w and not c.is_player() else null
	return mission != null and is_kind(mission, PATROL)


## The ship [param w]'s pilots fly beside instead of their leader's: an NPC who leads an escort isn't
## followed, all of them keep beside the cargo ship. Null otherwise.
func charge_for(w: LedWing) -> Ship:
	var mission := of(w)
	var leader := _wings._who(w.leader_pilot_id)
	return _charge_of(mission) if mission and is_kind(mission, ESCORT) and leader and not leader.is_player() else null


## Sees that somebody fit to leads [param w]. Returns why nobody does, or "".
func _keep_led(w: LedWing, seconds: float) -> String:
	var leader := _wings._who(w.leader_pilot_id)
	var order := _wings.order_of(w)
	var gone := false
	if leader and not _wings._is_of_side(w, leader):
		left(w, leader.pilot_id)
		leader = null
		gone = true
	elif leader and not leader.is_player():
		gone = order == null or not leader.pilot_id in order.claims  # Gone home, damaged.
	if gone or _wings._away_too_long(w, leader, seconds):
		if not hand_over(w, leader):
			# An NPC waiting its turn at the bay, with nobody out before it, isn't lost.
			return "" if leader and not gone and not leader.is_player() else "nobody is left to lead it"
		return ""
	# Somebody who only leads for now makes way.
	var best := _next_leader(w)
	if best and leader and _standing(w, best) > _standing(w, leader):
		hand_over(w, leader)
	return ""


## Gives [param w] to whoever should lead it after [param old] (null: gone from the world), who stays in it
## unless [param stays] is false. With nobody out flying, [param or_aboard] also takes somebody who isn't: they have
## the 2 minutes to launch. False when nobody can.
func hand_over(w: LedWing, old: Character, stays := true, or_aboard := false) -> bool:
	var next := _next_leader(w)
	if next == null and or_aboard:
		next = _next_leader(w, true)
	if next == null:
		return false
	if old == null:
		left(w, w.leader_pilot_id)  # Not a member any more, so nothing else would free them of it.
	var order := _wings.order_of(w)
	w.remove(next.pilot_id)
	if old and stays and old.is_player():
		w.members.append(old.pilot_id)
	elif old and order and old.pilot_id in order.claims:
		w.members.push_front(old.pilot_id)
	w.leader_pilot_id = next.pilot_id
	w.leader_away_seconds = 0.0
	if not next.is_player():
		_give_first_order(w, of(w))
	_set_leader(of(w), next)
	Log.log([next.name, " leads wing ", w.id, " now"], Log.MessageType.INFO)
	for c in _players_in(w):
		_wings._tell(c, "You lead the wing now" if c == next else "%s leads the wing now" % next.titled_name())
	return true


## What an NPC's wing does until its leader gives orders (WingLeader), which takes the leader out flying:
## keep beside it, or the cargo ship, and fight what comes near.
func _give_first_order(w: LedWing, mission: Objective) -> void:
	w.tell(0, WingOrder.of(LedWings.Order.COVER if is_kind(mission, ESCORT) else LedWings.Order.ENGAGE_AT_WILL))


## Who of [param w] should lead it if its leader doesn't: of those out flying, whoever has the best claim
## (_standing), and of them the highest rank. At random among equals. [param aboard]: of those aboard a station too.
func _next_leader(w: LedWing, aboard := false) -> Character:
	var best: Array[Character] = []
	var best_score := -1
	var ladder := _ladder(w)
	for id in w.members:
		var c := _wings._who(id)
		if c == null or not c.player_connected or c.ai_flies or (LedWings.is_away(c) and not aboard):
			continue
		var score := _standing(w, c) * 1000 + Console.rank_on(c, ladder) + 1  # A rank of another ladder: 0.
		if score > best_score:
			best.clear()
			best_score = score
		if score == best_score:
			best.append(c)
	return best.pick_random() if best else null


## How good a claim [param c] has to lead: a player of the rank, an NPC of the rank, a player, an NPC.
func _standing(w: LedWing, c: Character) -> int:
	return int(_may_lead(w, c)) * 2 + int(c.is_player()) if c else -1


func _may_lead(w: LedWing, c: Character) -> bool:
	var side := _galaxy.factions.get_by_id(w.faction_id)
	return side != null and side.wing_rules != null \
			and side.wing_rules.pilots_for(Console.rank_on(c, _ladder(w)), _ladder(w)) > 0


func _ladder(w: LedWing) -> PackedStringArray:
	var side := _galaxy.factions.get_by_id(w.faction_id)
	return side.get_ranks() if side else PackedStringArray()


## Everyone of the side reads who leads, and any rank may join now.
func _set_leader(mission: Objective, c: Character) -> void:
	_galaxy.state.objectives.set_params(mission.id, {"leader": c.titled_name(), "min_rank": ""})
	_count_pilots(wing_on(mission), mission)


## Keeps how many are in [param w], its leader and NPCs too, for the objectives panel: of the wing itself a client
## outside it knows nothing, and the mission's claims are only the players'.
func _count_pilots(w: LedWing, mission: Objective) -> void:
	var count := w.members.size() + 1
	if mission.params.get("pilots") != count:
		_galaxy.state.objectives.set_params(mission.id, {"pilots": count})


func _players_in(w: LedWing) -> Array[Character]:
	var out: Array[Character] = []
	for id: int in [w.leader_pilot_id] + w.members:
		var c := _wings._who(id)
		if c and c.is_player():
			out.append(c)
	return out
