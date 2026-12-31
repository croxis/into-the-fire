class_name Merit
extends Node
## Server: players' merit, and the ranks it brings (documentation/wing_leaders.md; owner,
## 2026-12-30). Kept by player and faction in WorldState.merit; what earns it and how much a
## rank takes is the faction's MeritRules. A child of Galaxy (Galaxy.merit).
##
## - Earned by award, from whoever counts the deed (PatrolShifts, KillPay, EscortPay, Market).
##   Whole points only: a fraction (a kill shared by three) waits in Record.rest for the next
##   award, so nothing is lost to rounding but a last part of a point at a restart.
## - At risk until the player has docked: is aboard a capital ship or station. Merit earned
##   there is safe at once. check() notices, however they came aboard.
## - Aboard, they get the highest rank their merit reaches (WorldState.promotions).
## - Shot down (lost): the merit since the last docking goes, and a tenth of that again,
##   rounded up. Too little left for the rank: demoted at once.
## - Told to nobody but the player, by Purse and a line on their HUD: a rank or a merit seen
##   by others would give away a Raider under cover.

const CHECK_TICKS := 10
## Part of what is lost that is lost again: one in this many, rounded up.
const PENALTY_PART := 10


class Record:
	var total := 0
	## The part of total earned since the player last docked.
	var since_docking := 0
	## Less than a point, waiting for the next award. Not saved.
	var rest := 0.0


## Multiplies all merit earned: the server's setting (--merit-rate).
var rate := 1.0

var _galaxy: Galaxy
## Player IDs with something to do once they are aboard: merit at risk, a rank or news waiting.
var _waiting := {}
## Player ID -> a line for their HUD, once they are back aboard something.
var _news: Dictionary[int, String] = {}
var _last_check := -CHECK_TICKS


func _init(galaxy: Galaxy) -> void:
	name = "Merit"
	_galaxy = galaxy


func _process(_delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and _galaxy.has_world() \
			and NetworkTime.tick - _last_check >= CHECK_TICKS:
		_last_check = NetworkTime.tick
		check()


## Player [param player_id] did something worth [param points] to [param faction]. Nothing for
## an NPC (0), or in a faction without MeritRules.
func award(player_id: int, faction: Faction, points: float) -> void:
	if player_id == 0 or faction == null or faction.merit_rules == null or points * rate <= 0.0:
		return
	var r := _record(player_id, faction)
	r.rest += points * rate
	var whole := floori(r.rest + 0.000001)  # Three thirds are one, not 0.9999.
	r.rest = maxf(r.rest - whole, 0.0)
	r.total += whole
	r.since_docking += whole
	_waiting[player_id] = true


## The players waiting who are aboard something now: their merit is safe, and they get their rank.
func check() -> void:
	if _waiting.is_empty():
		return
	for c: Character in _galaxy.zones.characters():
		var id := c.get_player_id()
		if not _waiting.has(id) or c.is_queued_for_deletion() or not is_aboard(c):
			continue
		_waiting.erase(id)
		_settle(c)
		if _news.has(id):
			ShipLaunch.tell(c.current_ship, c, _news[id])
			_news.erase(id)


## Gives [param c], a player, the rank called [param title] in their faction's ladder, and the
## merit it takes where any is earned: the host's console, for playtests. False: no such rank.
func set_rank(c: Character, title: String) -> bool:
	var ladder := c.faction.get_ranks() if c.faction else PackedStringArray()
	if title not in ladder:
		return false
	c.rank = ladder.find(title)
	_galaxy.state.promote(c.get_player_id(), c.faction.resource_name, title)
	if c.faction.merit_rules:
		var r := _record(c.get_player_id(), c.faction)
		r.total = 0
		for i in c.rank + 1:
			r.total = maxi(r.total, c.faction.merit_rules.ranks.get(ladder[i], 0))
		r.since_docking = 0
		_galaxy.saver.note_merit(c)
	return true


## [param c]'s ship is being destroyed. Call before they respawn: they come back at the rank
## they have left.
func lost(c: Character) -> void:
	var r := _record_of(c)
	if r == null:
		return
	r.rest = 0.0
	if r.since_docking == 0:
		return
	var cost := cost_of_loss(r)
	r.total -= cost
	r.since_docking = 0
	var text := "Shot down: %d merit lost" % cost
	if _demote(c, r.total):
		text += ". You are demoted to %s" % c.rank_name()
		Log.log([c.name, " is demoted to ", c.rank_name()], Log.MessageType.INFO)
	_news[c.get_player_id()] = text
	_waiting[c.get_player_id()] = true
	_galaxy.saver.note_merit(c)


## What being shot down now would cost: never more than there is.
static func cost_of_loss(r: Record) -> int:
	@warning_ignore("integer_division")
	return mini(r.since_docking + (r.since_docking + PENALTY_PART - 1) / PENALTY_PART, r.total)


## Whether [param c] is aboard a capital ship or station: not out in a small craft.
static func is_aboard(c: Character) -> bool:
	return c.current_ship != null and (c.current_ship.is_capital or c.current_ship.is_station)


## Whether [param c], at their rank, earns the smaller sums (MeritRules.senior_rank).
static func is_senior(c: Character) -> bool:
	return c.faction.merit_rules.is_senior(c.rank, c.faction.get_ranks())


## What [param c]'s own client is told, and nobody else's: {faction, total, at_risk (what being
## shot down now would cost), rank, next (the rank merit brings next, "": none), needs (its
## merit)}; {} where no merit is earned.
func status_of(c: Character) -> Dictionary:
	if c == null or not c.is_player() or c.faction == null or c.faction.merit_rules == null:
		return {}
	var r := _record_of(c)
	var rules := c.faction.merit_rules
	var next := rules.next_after(c.rank, c.faction.get_ranks())
	return {"faction": c.faction.resource_name, "total": r.total if r else 0, "at_risk": cost_of_loss(r) if r else 0,
			"rank": c.rank_name(), "next": next, "needs": rules.ranks.get(next, 0)}


## A world continued from a save: whoever holds an earned rank has at least its merit (owner,
## 2026-12-30; ranks were earned without merit until slice 2, and a scenario may ask more than it
## did), and what was waiting for them to dock waits again.
func world_loaded() -> void:
	for player_id: int in _galaxy.state.promotions:
		for faction_name: String in _galaxy.state.promotions[player_id]:
			var faction := _galaxy.factions.find_by_name(faction_name)
			if faction == null or faction.merit_rules == null:
				continue
			var needs: int = faction.merit_rules.ranks.get(_galaxy.state.promoted_rank(player_id, faction_name), 0)
			if needs > 0:
				var r := _record(player_id, faction)
				r.total = maxi(r.total, needs)
	for player_id: int in _galaxy.state.merit:
		_waiting[player_id] = true


## The world ended.
func forget_world() -> void:
	_waiting.clear()
	_news.clear()
	_last_check = -CHECK_TICKS  # The next world may count from 0 again.


func _record(player_id: int, faction: Faction) -> Record:
	var by_faction: Dictionary = _galaxy.state.merit.get_or_add(player_id, {})
	if not by_faction.has(faction.resource_name):
		by_faction[faction.resource_name] = Record.new()
	return by_faction[faction.resource_name]


## [param c]'s merit with their faction, or null: none yet, or it gives none.
func _record_of(c: Character) -> Record:
	if not c.is_player() or c.faction == null or c.faction.merit_rules == null:
		return null
	return _galaxy.state.merit.get(c.get_player_id(), {}).get(c.faction.resource_name)


## [param c] is aboard: what they have is safe, and brings its rank.
func _settle(c: Character) -> void:
	var r := _record_of(c)
	if r == null:
		return
	var had_risk := r.since_docking > 0
	r.since_docking = 0
	var rank := c.faction.merit_rules.rank_for(r.total, c.faction.get_ranks())
	if rank > c.rank:
		var opens := c.faction.get_ranks().find(c.faction.merit_rules.hyperspace_patrol_rank)
		var text := "You are promoted to %s" % c.faction.rank_name(rank)
		if c.rank < opens and rank >= opens:
			text += ": hyperspace patrols are open to you"
		if c.faction.takes_any_craft(rank) and not c.faction.takes_any_craft(c.rank):
			text += ": you may fly any free ship of your side"
		c.rank = rank
		_galaxy.state.promote(c.get_player_id(), c.faction.resource_name, c.rank_name())
		ShipLaunch.tell(c.current_ship, c, text)
		Log.log([c.name, " is promoted to ", c.rank_name()], Log.MessageType.INFO)
	elif not had_risk:
		return
	_galaxy.saver.note_merit(c)


## Takes a rank [param total] merit no longer reaches from [param c]. Only one they earned:
## their faction's starting rank stays. Returns whether it did.
func _demote(c: Character, total: int) -> bool:
	var earned := _galaxy.state.promoted_rank(c.get_player_id(), c.faction.resource_name)
	var rules := c.faction.merit_rules
	if earned == "" or total >= rules.ranks.get(earned, 0):
		return false
	var left := rules.rank_for(total, c.faction.get_ranks())
	_galaxy.state.promote(c.get_player_id(), c.faction.resource_name, c.faction.rank_name(left))
	c.rank = maxi(left, c.faction.starting_rank_index())
	for o in _galaxy.state.objectives.claimed_by(c.pilot_id):  # They come back as the same pilot.
		if not o.rank_allows(c):
			_galaxy.state.objectives.release(o.id, c.pilot_id)
	return true
