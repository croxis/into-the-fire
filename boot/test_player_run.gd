class_name TestPlayerRun
extends Node
## What a test player (--testplayer) does by itself once it is aboard: its
## launch, trade, turret, flight, docking and jump, for automated two-process
## tests. The flags are described in LaunchOptions, and
## documentation/command_line.md.
##
## It acts as a player would: it presses the HUD's buttons, holds input actions
## and sends the RPCs the consoles send. The join smoke test and the lag runs
## read its "Test player ..." log lines.
##
## entry.gd makes one with [method for_options], so there is none in a normal
## game. It starts as it enters the tree and waits to be aboard.

var options: LaunchOptions
var galaxy: Galaxy


## The run [param run_options] ask for, or null when they ask for none: only
## --launch and --gun start one, the other flags add steps to it.
static func for_options(run_options: LaunchOptions, in_galaxy: Galaxy) -> TestPlayerRun:
	if not (run_options.launch or run_options.gun):
		return null
	var run := TestPlayerRun.new()
	run.name = "TestPlayerRun"
	run.options = run_options
	run.galaxy = in_galaxy
	return run


func _ready() -> void:
	galaxy.hud.help.progress.persist = false  # Its key presses aren't the player's.
	if options.launch:
		_launch_when_aboard()
	else:
		_gun_when_aboard()


## --launch: press Launch once a HUD with it appears, as a player would: the
## ready room's (a console HUD), or the passenger HUD of a carrier without one.
func _launch_when_aboard() -> void:
	var hud: HudLayer = galaxy.hud
	while _launch_hud(hud) == null:
		await get_tree().create_timer(0.5).timeout
	await get_tree().create_timer(1.0).timeout
	# The carrier it launches from, for --dock: the ship it is aboard now.
	var me: Character = galaxy.zones.player_character(LocalGameManager.player_id)
	var carrier: Ship = me.current_ship if me else null
	if options.trade:
		await _trade_from_hangar(me)
	Log.log(["Test player launching"], Log.MessageType.INFO)
	_launch_hud(hud).request_launch.emit()
	_press_launch_again(hud, carrier)  # Not awaited: the steps after a launch start as before.
	await _after_launch(carrier)


## --trade: buys one unit of the smallest good the market of the station
## [param me] is aboard trades into the last stored ship its ready room lists
## (hangars #49), as the trade screen would, and waits up to 10 s for the answer.
func _trade_from_hangar(me: Character) -> void:
	var market := Market.aboard(me)
	var hangar := me.current_console.get_capability(HangarCapability) as HangarCapability \
			if me and me.current_console else null
	for wait in 20:
		if hangar == null or market == null or not hangar.choices.is_empty():
			break
		await get_tree().create_timer(0.5).timeout
	var rows := hangar.choices.filter(func(row: Dictionary) -> bool: return int(row.id) != 0) if hangar else []
	if market == null or market.goods().is_empty() or rows.is_empty():
		Log.log(["Test player can't trade here: no market or no stored ship"], Log.MessageType.WARNING)
		return
	var goods := market.goods()
	goods.sort_custom(func(a: StringName, b: StringName) -> bool:
			return Content.registry.good(a).volume_m3 < Content.registry.good(b).volume_m3)
	var answer := []
	market.trade_answered.connect(func(why: String) -> void: answer.append(why), CONNECT_ONE_SHOT)
	var ship_id := int(rows.back().id)  # The newest: NPC pilots take the oldest first.
	Log.log(["Test player buying 1 ", goods[0], " into ship ", ship_id], Log.MessageType.INFO)
	market.request_trade.rpc_id(1, goods[0], 1, false, market.quote_buy(goods[0], 1), false, ship_id)
	for wait in 20:
		if not answer.is_empty():
			break
		await get_tree().create_timer(0.5).timeout
	Log.log(["Test player's trade answered: ", answer[0] if answer and answer[0] else ("Done" if answer else "nothing")],
			Log.MessageType.INFO)


## --launch refused (the ship picked went to someone first, hangars #46):
## press again every 3 s while still aboard [param carrier], as a player would
## once their list refreshes.
func _press_launch_again(hud: HudLayer, carrier: Ship) -> void:
	for again in 10:
		await get_tree().create_timer(3.0).timeout
		var me: Character = galaxy.zones.player_character(LocalGameManager.player_id)
		if me == null or me.current_ship != carrier or _launch_hud(hud) == null:
			return
		Log.log(["Test player launching again"], Log.MessageType.INFO)
		_launch_hud(hud).request_launch.emit()


## --gun: once aboard, ask for the first turret console, as a player would from
## the console list, then traverse it, reversing every 2 s (--fire: and fire).
func _gun_when_aboard() -> void:
	var character: Character = null
	while character == null or character.current_ship == null:
		await get_tree().create_timer(0.5).timeout
		character = galaxy.zones.player_character(LocalGameManager.player_id)
	var ship := character.current_ship
	await get_tree().create_timer(1.0).timeout
	Log.log(["Test player taking Turret1 on ", ship.name], Log.MessageType.INFO)
	ship.crew.request_console.rpc_id(1, NodePath("Consoles/Turret1"))
	while character.current_console == null or not character.current_console.get_capability(TurretCapability):
		await get_tree().create_timer(0.5).timeout
	Log.log(["Test player gunning ", character.current_console.name], Log.MessageType.INFO)
	if options.fire:
		Input.action_press("fire_primary")
	var left := true
	while is_inside_tree():
		Input.action_release("rotate_right_full" if left else "rotate_left_full")
		Input.action_press("rotate_left_full" if left else "rotate_right_full")
		left = not left
		await get_tree().create_timer(2.0).timeout


## The HUD on screen that has a Launch button, or null.
static func _launch_hud(hud: HudLayer) -> Control:
	if hud.passenger:
		return hud.passenger
	if hud.console_hud and hud.console_hud.has_signal(&"request_launch"):
		return hud.console_hud
	return null


func _after_launch(carrier: Ship) -> void:
	if options.fire or options.fly or options.fly_out:
		await get_tree().create_timer(3.0).timeout  # Clear of the arm.
	if options.fire:
		Log.log(["Test player holding the trigger"], Log.MessageType.INFO)
		Input.action_press("fire_primary")
	if options.fly:
		_fly_pattern()
	elif options.fly_out:
		Log.log(["Test player flying straight out"], Log.MessageType.INFO)
		Input.action_press("forward_full_thrust")
	if options.dock:
		_dock_request(carrier)
	if options.jump:
		await get_tree().create_timer(3.0).timeout  # Clear of the arm.
		_jump_run()


## --jump: asks the nearest jump gate in its system to open, then flies into
## its vortex (JumpRunPilot) and logs the way through: crossing the mouth,
## hyperspace, out of the blue exit.
func _jump_run() -> void:
	var me: Character = galaxy.zones.player_character(LocalGameManager.player_id)
	var ship: Ship = me.current_ship if me else null
	var gate: SpaceObject = null
	while gate == null and is_inside_tree():
		ship = me.current_ship if me and is_instance_valid(me) else null
		var system := System.find_for(ship) if ship else null
		var nearest := INF
		for o in system.get_objects() if system else []:
			if o.get_component(JumpGateControl) and o.global_position.distance_to(ship.global_position) < nearest:
				gate = o
				nearest = o.global_position.distance_to(ship.global_position)
		if gate == null:
			await get_tree().create_timer(0.5).timeout
	Log.log(["Test player flying to ", gate.name, ", ",
			roundi(gate.global_position.distance_to(ship.global_position)), " m away"], Log.MessageType.INFO)
	var asked := false  # Asked near the mouth: an idle gate closes 30 s after it is open (JumpGateControl).
	var mouth_node := gate.get_node("VortexMouth") as Node3D
	var rails := gate.get_component(OrbitRails) as OrbitRails
	var last_log := 0
	var pressed := PackedStringArray()
	while is_inside_tree() and is_instance_valid(ship) and is_instance_valid(gate) and not ship.rides.entry \
			and System.find_for(ship) == System.find_for(gate):
		var relative := ship.linear_velocity - (rails.velocity() if rails else Vector3.ZERO)
		var mouth := mouth_node.global_transform
		if not asked and mouth.origin.distance_to(ship.global_position) < 3500.0:
			asked = true
			Log.log(["Test player: asking ", gate.name, " to open"], Log.MessageType.INFO)
			(gate.get_component(JumpGateControl) as JumpGateControl).request_jump.rpc_id(1)
		var actions := JumpRunPilot.actions_for(JumpRunPilot.thrust(ship.global_transform, relative, mouth))
		for a in actions[1]:
			Input.action_release(a)
		for a in actions[0]:
			Input.action_press(a)
		pressed = actions[0]
		if Time.get_ticks_msec() - last_log > 2000:
			last_log = Time.get_ticks_msec()
			Log.log(["Test player jump run: at ", mouth.affine_inverse() * ship.global_position,
					" in the mouth's frame, ", roundi(relative.length()), " m/s relative"], Log.MessageType.INFO)
		await get_tree().physics_frame
	for a in pressed:
		Input.action_release(a)
	if is_instance_valid(ship) and ship.rides.entry:
		Log.log(["Test player crossed the mouth at tick ", ship.rides.entry.start_tick], Log.MessageType.INFO)
	# Into hyperspace: the ship comes out of the blue exit as a new node there.
	var start := Time.get_ticks_msec()
	while is_inside_tree() and Time.get_ticks_msec() - start < 20000:
		# Moved to another zone, the player's character is a new node there.
		var character: Character = galaxy.zones.player_character(LocalGameManager.player_id)
		var now: Ship = character.current_ship if character else null
		var zone := System.find_for(now) if now else null
		if now and zone and zone == galaxy.zones.hyperspace():
			Log.log(["Test player in ", zone.name, ", riding out: ", now.rides.exit != null], Log.MessageType.INFO)
			_cross_hyperspace(now)
			return
		await get_tree().create_timer(0.25).timeout
	Log.log(["Test player: not in hyperspace 20 s after the mouth"], Log.MessageType.WARNING)


## --jump, once [param ship] is in hyperspace: flies to a beacon it
## knows but isn't beside (the other end of the beam it came out on) at the speed limit, and in
## through the entry that opens there; logs the trip and where it comes out.
func _cross_hyperspace(ship: Ship) -> void:
	var start := Time.get_ticks_msec()
	var zone := ship.get_current_system()
	var target := Vector3.INF  # Kept when the beacon drops out of the picture.
	while is_inside_tree() and is_instance_valid(ship) and target == Vector3.INF:
		for o in zone.get_objects():
			if o.tachyon_halo_m > 0.0 and o.global_position.distance_to(ship.global_position) > o.tachyon_halo_m:
				target = o.global_position
		await get_tree().physics_frame
	var last_log := 0
	var pressed := PackedStringArray()
	while is_inside_tree() and is_instance_valid(ship) and not ship.rides.entry:
		var want := JumpRunPilot.crossing_velocity(ship.global_position, target)
		var actions := JumpRunPilot.actions_for(
				JumpRunPilot.thrust_toward(ship.global_transform, ship.linear_velocity, want))
		for a in actions[1]:
			Input.action_release(a)
		for a in actions[0]:
			Input.action_press(a)
		pressed = actions[0]
		if Time.get_ticks_msec() - last_log > 5000:
			last_log = Time.get_ticks_msec()
			Log.log(["Test player crossing: ", roundi(target.distance_to(ship.global_position)), " m to go, ",
					roundi(ship.linear_velocity.length()), " m/s"], Log.MessageType.INFO)
		await get_tree().physics_frame
	for a in pressed:
		Input.action_release(a)
	Log.log(["Test player ", "crossed hyperspace in " if is_instance_valid(ship) else "lost in hyperspace after ",
			roundi((Time.get_ticks_msec() - start) / 1000.0), " s"], Log.MessageType.INFO)
	await get_tree().create_timer(6.0).timeout
	var character: Character = galaxy.zones.player_character(LocalGameManager.player_id)
	var now: Ship = character.current_ship if character else null
	var out := System.find_for(now) if now else null
	Log.log(["Test player came out in ", out.name if out else "?"], Log.MessageType.INFO)


## --dock: asks [param carrier], the ship it launched from, to dock, as the
## comms menu would, and logs each status the server sends.
func _dock_request(carrier: Ship) -> void:
	await get_tree().create_timer(5.0).timeout  # In the fighter by then.
	var me: Character = galaxy.zones.player_character(LocalGameManager.player_id)
	if carrier == null or not is_instance_valid(carrier):
		Log.log(["Test player: no carrier to dock with"], Log.MessageType.WARNING)
		return
	Log.log(["Test player asking ", carrier.name, " to dock"], Log.MessageType.INFO)
	carrier.comms.request_docking.rpc_id(1)
	var last := {}
	while is_inside_tree() and me and is_instance_valid(me) and me.current_ship:
		if me.current_ship.comms.dock_status != last:
			last = me.current_ship.comms.dock_status
			Log.log(["Test player dock status: ", DockStatusLabel.text_for(last, String(carrier.name)), " ", last],
					Log.MessageType.INFO)
		await get_tree().create_timer(0.5).timeout


## --fly: full thrust, then turns that change every 2 s (yaw, pitch, roll and
## combinations), as a pilot steering would; prediction tests count the
## corrections this costs.
func _fly_pattern() -> void:
	Log.log(["Test player flying a pattern"], Log.MessageType.INFO)
	Input.action_press("forward_full_thrust")
	var turns: Array[Array] = [["rotate_left_full"], ["rotate_up_full"], ["rotate_right_full", "clockwise_full"],
			[], ["rotate_down_full", "rotate_left_full"], ["counter_clockwise_full"]]
	var i := 0
	while is_inside_tree():
		for action in turns[i % turns.size()]:
			Input.action_press(action)
		await get_tree().create_timer(2.0).timeout
		for action in turns[i % turns.size()]:
			Input.action_release(action)
		i += 1
