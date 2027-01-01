class_name WingCommands
extends RefCounted
## Console commands (LimboConsole, the ` key) for wings (LedWings). "wing" sends the
## server the same requests as the wing menu (WingMenu), so a joined player may use it too, and the answers
## come on the HUD. It is the only way to join a summoned one. "player_rank", "npc_raiders" and "wing_mission"
## are the host's, for playtests.

const ORDERS := {"form": LedWings.Order.FORM_UP, "attack": LedWings.Order.ATTACK,
		"engage": LedWings.Order.ENGAGE_AT_WILL, "cover": LedWings.Order.COVER, "hold": LedWings.Order.HOLD_HERE,
		"home": LedWings.Order.RETURN_TO_BASE}

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the commands to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(wing, "wing",
			"Lead a wing: wing summon | form, attack, engage, cover, hold or home [pilot]; attack and cover are about"
			+ " your target. Fly in one: wing join <leader> | leave")
	LimboConsole.register_command(player_rank, "player_rank",
			"Give a player a rank, for playtests: player_rank Anna Lieutenant (host only)")
	LimboConsole.register_command(npc_raiders, "npc_raiders",
			"Bring Raider fighters that attack your ship, for playtests: npc_raiders [how many] [km ahead] (host only)")
	LimboConsole.register_command(wing_mission, "wing_mission",
			"Have your home base offer a wing mission now: wing_mission patrol [minutes] | escort (host only)")


func wing(action: String, who := "") -> void:
	var asks := _galaxy.led_wings
	match action:
		"summon":
			asks.request_summon.rpc_id(1)
		"form", "attack", "engage", "cover", "hold", "home":
			var pilot := _pilot_called(who) if who else null
			if who and pilot == null:
				LimboConsole.warn("No pilot called %s in sight" % who)
				return
			var order: LedWings.Order = ORDERS[action]
			var me := _galaxy.zones.player_character(LocalGameManager.player_id)
			asks.request_order.rpc_id(1, order, pilot.pilot_id if pilot else 0,
					WingOrders.target_for(order, me, _galaxy.hud.targets.target()))
		"join":
			asks.request_join.rpc_id(1, who)
		"leave":
			asks.request_leave.rpc_id(1)
		_:
			LimboConsole.warn("wing summon | form, attack, engage, cover, hold or home [pilot] | join <leader> | leave")


## False when refused.
func player_rank(player: String, rank: String) -> bool:
	if not _galaxy.multiplayer.is_server():
		LimboConsole.warn("Only the host can give ranks")
		return false
	for c in _galaxy.zones.characters():
		if c.is_player() and not c.is_queued_for_deletion() and String(c.name).nocasecmp_to(player) == 0:
			if _galaxy.merit.set_rank(c, rank):
				LimboConsole.info("%s is a %s now" % [c.name, rank])
				return true
			LimboConsole.warn("Ranks: %s" % ", ".join(c.faction.get_ranks() if c.faction else PackedStringArray()))
			return false
	LimboConsole.warn("No player called %s in the world" % player)
	return false


## The host's home base offers a mission at once: a patrol, threatened or not, over after [param minutes], or an
## escort for one of its cargo ships out in its system. False when refused.
func wing_mission(kind: String, minutes := WingMissions.PATROL_MINUTES) -> bool:
	if not _galaxy.multiplayer.is_server():
		LimboConsole.warn("Only the host can have missions offered")
		return false
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var base := _galaxy.led_wings.base_of(me) if me else null
	if base == null:
		LimboConsole.warn("You have no home base")
		return false
	var mission: Objective = null
	match kind:
		"patrol":
			mission = WingMissions.offer_patrol(_galaxy, base, clampi(minutes, 1, 60), true)
		"escort":
			for run in CommanderCargo.runs_of(_galaxy, base):
				mission = WingMissions.offer_escort(_galaxy, base, run)
				if mission:
					break
			if mission == null:
				LimboConsole.warn("No cargo ship of %s is on its way out here: send one with npc_cargo" % base.name)
				return false
		_:
			LimboConsole.warn("wing_mission patrol [minutes] | escort")
			return false
	if mission == null:
		LimboConsole.warn("%s flies no wing missions" % base.name)
		return false
	LimboConsole.info("Offered: %s. A Lieutenant or higher can lead it" % mission.description)
	return true


## [param count] Raider fighters [param km] ahead of the host's own ship, each ordered at it as the waves'
## pilots are at Babylon 5 (WaveDirector.order_attack). Needs a side called Raiders. False when refused.
func npc_raiders(count := 3, km := 8.0) -> bool:
	if not _galaxy.multiplayer.is_server():
		LimboConsole.warn("Only the host can bring Raiders")
		return false
	var side := _galaxy.factions.find_by_name("Raiders") if _galaxy.factions else null
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := me.current_ship if me else null
	if side == null or own == null or own.is_station:
		LimboConsole.warn("This world has no Raiders" if side == null else "You must be out flying")
		return false
	count = clampi(count, 1, 12)
	var system := System.find_for(own)
	var facing := own.global_basis.orthonormalized()
	for i in count:
		var at := own.global_position - facing.z * clampf(km, 1.0, 50.0) * 1000.0 \
				+ facing.x * 300.0 * (i - (count - 1) / 2.0)
		var ship := Content.instantiate(&"b5:raider_fighter") as Ship
		ship.ship_id = _galaxy.ids.next_ship()
		ship.name = "Raider %d" % ship.ship_id
		system.add_ship(ship)
		ship.faction_id = side.faction_id
		ship.place(Transform3D(facing.rotated(facing.y, PI), at))
		ship.linear_velocity = own.reference_velocity()
		var crew := ScenarioCrew.new()
		crew.name = "Raider Pilot %d" % ship.ship_id
		crew.faction = "Raiders"
		crew.console = ^"Consoles/Cockpit"
		var pilot := ScenarioLoader.spawn_crew(ship, crew, side, _galaxy.factions, _galaxy.ids, 1)
		var body := system.body_at(own.global_position)
		_galaxy.state.objectives.assign(Objective.Type.INTERCEPT, 0, pilot.pilot_id, side.faction_id, {
				"position": own.global_position - system.body_position(body),
				"body": body,
				"contact_ship_id": own.ship_id,
				"anchor_ship_id": own.ship_id,
				"system": String(system.name),
			}, "Attack " + String(own.name))
	LimboConsole.info("%d Raider fighters, %.0f km ahead" % [count, clampf(km, 1.0, 50.0)])
	return true


## An NPC or player this machine knows of whose name, or a word of it, begins with [param who]:
## one beside us sooner than somebody further off, as only the server knows who is in the wing.
func _pilot_called(who: String) -> Character:
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var best: Character = null
	var nearest := INF
	for c in _galaxy.zones.characters():
		if c.is_queued_for_deletion():
			continue
		for part in [String(c.name)] + Array(String(c.name).split(" ")):
			if part.to_lower().begins_with(who.to_lower()):
				var away := 1e12  # In another system, or none: still found when nobody is nearer.
				if me and me.current_ship and c.current_ship \
						and System.find_for(me.current_ship) == System.find_for(c.current_ship):
					away = me.current_ship.global_position.distance_to(c.current_ship.global_position)
				if away < nearest:
					nearest = away
					best = c
	return best
