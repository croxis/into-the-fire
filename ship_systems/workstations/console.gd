extends Node3D
class_name Console
## A place aboard a ship or station where crew work: its capabilities (Helm,
## Weapons, Command, ...) decide what it does and, through their behaviour
## trees, what an NPC sitting here does (consoles slice 1, 2026-11-29).
##
## Seats: [member seats] characters at once (0: any number, a ready room).
## Access: a character must be aboard this console's ship, on its side, and
## hold at least [member min_rank] in its faction's ladder, and allowed by its
## captain (ShipCaptain.access_refusal, players only) (refusal). A ready
## room, ship vendor or Trade console (ConsoleCapability.is_public) seats anyone of its side, whatever
## their rank, and visitors not hostile to it (a ready room: any, to leave by). A player
## who qualifies takes a full console from an NPC (take): the NPC steps aside.
## Players never displace players. NPC crew fill empty consoles by
## [member priority] (CrewConsoles).

## How many may sit here at once; 0 for any number (a ready room).
@export var seats := 1
## The lowest rank allowed here: an index into the character's faction's
## ladder (Faction.get_ranks). A higher rank may always take a lower console.
@export var min_rank := 0
## NPC crew fill empty consoles highest priority first (bridge and helm high).
@export var priority := 0
## Whether idle NPC crew fill it on their own (CrewConsoles). Off for a ready
## room: waiting crew stay as they are; a commander may still order them in.
@export var npc_fill := true

@export_node_path("Camera3D") var camera_path: NodePath
## Its view: camera_path's camera, else one a capability offers (view_camera():
## a turret console uses its turret's own camera, so one console scene serves
## any ship's turrets), else none (the ship's camera is shown instead).
@onready var camera: Camera3D = _find_camera()
## Shown in the main window while a player sits here (see HudLayer). Optional:
## a console without one shows no HUD. The scene's root may define
## bind_console(console) to get this console.
@export var hud_scene: PackedScene
## The targeting HUD of a player here, instead of their ship's
## (Ship.targeting_hud_scene). Empty: the ship's.
@export var targeting_hud_scene: PackedScene
## Set this to use a HUD layer directly (unit tests). Otherwise Galaxy.hud.
var hud_layer: HudLayer

## Who sits here now, in the order they sat (server).
var occupants: Array[Character] = []
## The first to sit here, or null: the occupant of a one-seat console.
var occupant: Character:
	get:
		return occupants[0] if not occupants.is_empty() else null

## Its children that are capabilities, in scene order. Read-only, and kept until its
## children change: every ship asks several times a tick.
var capabilities: Array[ConsoleCapability]:
	get():
		# The count too: a child being added runs its _enter_tree and _ready before
		# child_order_changed is emitted, and may ask for itself.
		if _children_changed or get_child_count() != _children_seen:
			_find_capabilities()
		return _capabilities
var _capabilities: Array[ConsoleCapability] = []
var _children_changed := true
var _children_seen := 0


func _init() -> void:
	child_order_changed.connect(func() -> void: _children_changed = true)  # Added, removed or moved.


## A new list each time, so whoever is going through the last one can finish.
func _find_capabilities() -> void:
	var found: Array[ConsoleCapability] = []
	for child in get_children():
		if child is ConsoleCapability:
			found.append(child as ConsoleCapability)
	found.make_read_only()
	_capabilities = found
	_children_seen = get_child_count()
	_children_changed = false


func _find_camera() -> Camera3D:
	var own := get_node_or_null(camera_path) as Camera3D
	if own:
		return own
	for c in capabilities:
		if c.has_method(&"view_camera") and c.view_camera():
			return c.view_camera()
	return null


## The ship or station this console is aboard, or null.
func ship() -> Ship:
	var n := get_parent()
	while n and not n is Ship:
		n = n.get_parent()
	return n as Ship


## Who sits here, from the characters' replicated seats: the same on server and
## clients (occupants is the server's own list, empty on a client).
func seated() -> Array[Character]:
	var out: Array[Character] = []
	var here := ship()
	if here == null:
		return occupants.duplicate()
	for c in here.get_crew():
		if c.current_console == self and not c.is_queued_for_deletion():
			out.append(c)
	return out


## Whether every seat is taken (never, for any number of seats). Characters
## freed without leaving (killed, removed) no longer hold a seat.
func is_full() -> bool:
	_prune()
	return seats > 0 and occupants.size() >= seats


func _prune() -> void:
	occupants = occupants.filter(func(c: Variant) -> bool:
			return is_instance_valid(c) and not (c as Character).is_queued_for_deletion())


## [param character]'s rank on the ship's ladder ([param ladder]): its index
## when it uses that ladder, else where its rank's name stands in it (-1: not
## there). A wing with a ladder of its own is measured by name.
static func rank_on(character: Character, ladder: PackedStringArray) -> int:
	var mine := character.faction
	var own := mine.get_ranks() if mine else PackedStringArray()
	if ladder.is_empty() or own == ladder:
		return character.rank
	return ladder.find(character.rank_name())


## Why [param character] may not sit here, or "" when it may (seats aside:
## see take). Server: aboard this console's ship, on its side, rank enough.
func refusal(character: Character) -> String:
	if character == null or character.is_queued_for_deletion():
		return "nobody"
	var here := ship()
	if here == null or character.current_ship != here:
		return "not aboard"
	# Play-testing (System.players_use_any_console, set by a scenario): players
	# may use any console aboard, but not an enemy there under a cover, nor one in a
	# military (Faction.military, #88): their rank decides, wherever they are.
	var where := System.find_for(here)
	if where and where.players_use_any_console and character.is_player() \
			and not (character.faction and character.faction.military) \
			and not Hostility.hostile(here.faction, character.faction, here):
		return ""
	var side := here.faction
	var mine := character.faction
	if side and (mine == null or mine.top_faction != side.top_faction):
		# A visitor not hostile to the ship's side, who docked here (Q6), may
		# wait in its ready room to launch, or see its ship vendor; its rank is on another ladder.
		# Turned hostile while aboard (FactionScores), they may still leave, or they would be stuck here.
		if mine and is_public() and (get_capability(HangarCapability)
				or not Hostility.attacks(side, character.faction_to(side), here)):
			return ""
		return "not this ship's side"
	# Its captain's access (economy slice 7a, #35): crew list, rank, or anyone
	# of the side. Not for the ready room, which anyone may wait in to launch, the ship vendor or the Trade console.
	# Nor any rank there: a trading company's lowest is on no ladder but its own.
	if is_public():
		return ""
	var barred := ShipCaptain.access_refusal(here, character)
	if barred:
		return barred
	# min_rank is on the ship's ladder: its faction's, or the character's own
	# when the ship has none (no faction). A side with no ranks at all (PvE's
	# Raiders) has nobody to tell apart: anyone of it may sit.
	var ladder := side.get_ranks() if side else PackedStringArray()
	if side and ladder.is_empty():
		return ""
	if rank_on(character, ladder) < min_rank:
		var named := side if side else mine
		var needed := named.rank_name(min_rank) if named else ""
		return "needs rank %s" % (needed if needed else str(min_rank))
	return ""


## Whether anyone not hostile may sit here (ConsoleCapability.is_public).
func is_public() -> bool:
	return capabilities.any(func(c: ConsoleCapability) -> bool: return c.is_public())


## Server: seats [param character] here if it may, making room when a player
## takes a full console from an NPC (the NPC steps aside: vacate). Returns why
## not, or "" when seated. Leaves any console it sat at first.
func take(character: Character) -> String:
	var why := refusal(character)
	if why:
		return why
	if character in occupants:
		return ""
	if is_full():
		var npc := _displaceable_by(character)
		if npc == null:
			return "full"
		vacate(npc)
		Log.log([npc.name, " gives ", name, " to ", character.name], Log.MessageType.INFO)
	if character.current_console:
		character.current_console.vacate(character)
	return "" if occupy(character) else "full"


## The NPC [param character] may displace here: only a player displaces, only
## NPCs, the last to sit first. Null when nobody may be.
func _displaceable_by(character: Character) -> Character:
	if not character.is_player():
		return null
	for i in range(occupants.size() - 1, -1, -1):
		if not occupants[i].is_player():
			return occupants[i]
	return null


## Whether an RPC can reach [param character]'s player now: connected, to
## this server (or this machine itself). A disconnected player's character
## stays in the world (and may be moved, ZoneTransfer); an RPC to a peer that
## isn't there is an engine error.
func _reachable(character: Character) -> bool:
	if not character.player_connected:
		return false
	var peer := character.multiplayer_id
	return peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers()


## Seats [param character] here (server), no checks but a free seat: scenario
## crew and launches use it directly; requests go through take.
func occupy(character: Character) -> bool:
	if is_full() or character in occupants:
		return false
	Log.detail(Log.Category.CREW, [character.name, "trying to sit at", self.name, "on", character.current_ship],
			Log.MessageType.QUESTION)
	occupants.append(character)
	character.seat = character.get_path_to(self)  # Also sets current_console; replicated.
	# Only players get a view and a HUD. NPC crew carry the server's peer id, so
	# without this check a host-and-play server would show them on the host.
	if character.is_player() and _reachable(character):
		if camera:
			set_camera.rpc_id(character.multiplayer_id)
		elif ship():
			ship().crew.show_view(character.multiplayer_id)  # No camera here (a ready room): the ship's.
		_show_hud.rpc_id(character.multiplayer_id)

	var c_state: LimboState = character.get_node("BrainHSM/OperatingConsoleState")
	var bt_player: BTPlayer  = c_state.bt_player
	var combo_tree: BehaviorTree = BehaviorTree.new()
	var parallel: BTParallel = BTParallel.new()
	# Consoles also hold cameras, reticles and UI, so only capabilities count.
	var role_count := 0
	for capability in capabilities:
		if capability.behavior_tree:
			var subtree: BTSubtree = BTSubtree.new()
			subtree.set_subtree(capability.behavior_tree)
			parallel.add_child(subtree)
			role_count += 1
	# The console is alive as long as at least one role is working.
	# Only fail if EVERY role reports FAILURE.
	parallel.num_failures_required = maxi(role_count, 1)
	parallel.num_successes_required = 0
	# Do not force re-enter; let continuous tasks stay RUNNING.
	parallel.repeat = false
	combo_tree.set_root_task(parallel)
	var hsm_blackboard: Blackboard = character.hsm.get_blackboard()
	bt_player.set_blackboard(hsm_blackboard)

	bt_player.behavior_tree = combo_tree
	bt_player.active = true

	character.hsm.dispatch(&"move_console")
	Log.detail(Log.Category.CREW, [character.name, "sat at", self.name, "on", character.current_ship],
			Log.MessageType.SUCCESS)
	return true


## [param character] leaves (server); no argument: everyone here leaves. Its
## console trees stop and its brain goes back to idle, ready for another seat.
func vacate(character: Character = null) -> void:
	var leaving: Array[Character] = []
	if character == null:
		leaving.assign(occupants)
	else:
		leaving.append(character)
	for c in leaving:
		if not c in occupants:
			continue
		occupants.erase(c)
		if not is_instance_valid(c):
			continue
		if c.is_player() and _reachable(c):  # A gone peer gets no RPC.
			_hide_hud.rpc_id(c.multiplayer_id)
			if c.current_ship and c.current_ship == ship():
				ship().crew.show_view(c.multiplayer_id)  # Still aboard: the ship's view.
		c.seat = NodePath()  # Also clears current_console; replicated.
		var c_state := c.get_node_or_null("BrainHSM/OperatingConsoleState")
		var bt_player: BTPlayer = c_state.bt_player if c_state else null
		if bt_player:
			bt_player.active = false
			bt_player.behavior_tree = null  # The player is kept for the next seat.
		if c.hsm and c.hsm.is_active():
			c.hsm.dispatch(&"leave_console")
	var helm := get_capability(HelmCapability) as HelmCapability
	if helm and occupants.is_empty():
		helm.let_go()


@rpc("call_local")
func set_camera():
	Log.log(["Setting Camera"], Log.MessageType.QUESTION)
	if camera == null:
		return
	camera.far = 30000
	camera.near = 0.3
	camera.current = true


## Sent by the server to the player who sat down here.
@rpc("call_local")
func _show_hud() -> void:
	var hud := _hud()
	if hud:
		hud.show_console(self, hud_scene)


## Sent by the server to the player who left this console.
@rpc("call_local")
func _hide_hud() -> void:
	var hud := _hud()
	if hud:
		hud.hide_console(self)


func _hud() -> HudLayer:
	if hud_layer:
		return hud_layer
	var g := Galaxy.find_for(self)
	return g.hud if g else null


## The views a player here switches between with camera_change, in order after
## this console's own camera: paths from the console (the Hyperion's bridge and
## helm: its chase camera). Empty: the Starfury cockpit's own three cameras.
@export var other_cameras: Array[NodePath] = []


## Client: the next view in turn (camera_change).
func change_camera():
	Log.log(["Changing Camera for: ", self.name, "on", $".".name], Log.MessageType.QUESTION)
	var views := views_in_turn()
	if not views.is_empty():
		var now := views.find(get_viewport().get_camera_3d())
		views[(now + 1) % views.size()].current = true  # Not one of them (-1): the first.
		return
	if not has_node("Camera3DPilot"):
		return  # The ready room: its ship's camera is the only view.
	if $Camera3DPilot.current:
		$Camera3DChase.current = true
	elif $Node3D/OrbitCamera.current:
		$Camera3DPilot.current = true
	else:
		$Node3D/OrbitCamera.current = true


## This console's camera then its other_cameras that exist, or [] when it has
## no other_cameras (the Starfury cockpit switches its own way).
func views_in_turn() -> Array[Camera3D]:
	var views: Array[Camera3D] = []
	if other_cameras.is_empty():
		return views
	if camera:
		views.append(camera)
	for path in other_cameras:
		var c := get_node_or_null(path) as Camera3D
		if c and not c in views:
			views.append(c)
	return views


## The first capability that is an instance of [param type] (a class such as
## HelmCapability), or null. Prefer this over node names, which vary by scene.
func get_capability(type: Script) -> ConsoleCapability:
	for c in capabilities:
		if is_instance_of(c, type):
			return c
	return null


func has_capability(capability: String) -> bool:
	for c in capabilities:
		if c.name.to_lower() == capability.to_lower():
			return true
	return false
