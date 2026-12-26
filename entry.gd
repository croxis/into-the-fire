extends Node

var _dedicated_server := false
var _vr := false
var interface : XRInterface
var VR_DEBUG := false

const MainMenuScene := preload("res://ui/main_menu/main_menu.tscn")

var options: LaunchOptions
## Only exists when this process has a UI (not on a dedicated server).
var main_menu: Control
## The faction and spawn picker; only with a UI, and not for a test player
## given --faction (it spawns without the menu).
var join_flow: JoinFlow
## Debug console commands (host only). Kept here because the console's
## Callables hold no reference: a command object nobody keeps is freed at once.
var console_commands: Array[RefCounted] = []


func _input(event):
	if event.is_action_pressed("ui_cancel") and main_menu:
		main_menu.visible = not main_menu.visible
	if Input.is_action_pressed("ui_debug"):
		Log.log(["Debug UI"], Log.MessageType.INFO)
		$MonitorOverlay.visible = not $MonitorOverlay.visible


## Adds the debug console commands, once per run.
func register_console_commands(galaxy: Galaxy) -> void:
	console_commands = [
		JumpCommands.new(galaxy),  # jump_open, jump_close, jump_exit.
		TravelCommands.new(galaxy),  # npc_travel, for testing NPC travel.
		CargoCommands.new(galaxy),  # npc_cargo, for testing NPC cargo runs.
		EscortCommands.new(galaxy),  # npc_escort, for testing escorts.
		WorldCommands.new(galaxy),  # game_over, for playtests.
	]
	for commands in console_commands:
		commands.register()


func _ready():
	options = LaunchOptions.parse(OS.get_cmdline_args(),
			DisplayServer.get_name() == "headless", OS.has_feature("dedicated_server"))
	Log.shown_detail = options.log_detail
	Log.log(["Launch: ", options], Log.MessageType.INFO)
	if not options.unknown.is_empty():
		Log.log(["Ignored arguments: ", options.unknown], Log.MessageType.INFO)
	if options.dump_save:
		get_tree().quit(_dump_save(options.dump_path()))
		return
	$network.players = $Galaxy/Players
	register_console_commands($Galaxy)
	if options.frame_log:
		add_child(FrameProbe.new($Galaxy))
	$Galaxy.scene_loader = $loading.load_scenes  # One a frame, with a progress bar.
	$Galaxy.leave_requested.connect(_leave_to_menu)
	$network.server_lost.connect(_on_server_lost)
	if not options.headless:
		add_child(RenderWarmup.new())  # Draws every ship once behind the title screen.
	if options.wants_music():
		# Starts once someone is in a world (Galaxy.ready_to_spawn); the title screen keeps its own track.
		var music := MusicPlayer.new()
		music.name = "Music"
		music.galaxy = $Galaxy  # Follows the local player into and out of hyperspace.
		add_child(music)
		$Galaxy.ready_to_spawn.connect(music.start)
		$Galaxy.world_left.connect(music.reset)
	if options.has_ui():
		_add_main_menu()
		if not options.faction:
			join_flow = JoinFlow.new($Galaxy)
			add_child(join_flow)
	if options.wants_discord():
		_add_discord()

	match options.mode:
		LaunchOptions.Mode.DEDICATED:
			_start_dedicated()
		LaunchOptions.Mode.TEST_SERVER:
			_start_test_server()
		LaunchOptions.Mode.TEST_PLAYER:
			_start_test_player()
		LaunchOptions.Mode.CLIENT:
			_start_client()


## The menu builds option screens that need a real display server, so a
## dedicated server never creates it.
func _add_main_menu() -> void:
	main_menu = MainMenuScene.instantiate()
	main_menu.name = "MainMenu"
	main_menu.visible = false
	add_child(main_menu)
	move_child(main_menu, $network.get_index() + 1)  # Same draw order as before.
	main_menu.join_game.connect(func(_ip, _port, player_name, _s, _p) -> void:
			_show_role("Client", player_name))
	main_menu.join_game.connect($network._on_main_menu_join_game)
	main_menu.new_game.connect(_on_main_menu_new_game)
	main_menu.load_page.dir = options.worlds_dir()
	main_menu.no_save = options.no_save
	main_menu.load_page.continue_game.connect(_on_continue_game)
	main_menu.set_msaa.connect($DisplayManager._on_main_menu_set_msaa)
	main_menu.set_resolution.connect($DisplayManager.set_resolution)
	# set_ssaa has no handler yet; the old scene connection pointed at a missing method.
	main_menu.set_taa.connect($DisplayManager._on_main_menu_set_taa)


## Discord rich presence, only where someone plays on a screen. (The Discord
## GDExtension itself is loaded by the engine at startup in every mode; this
## keeps its client and per-frame callbacks off servers and headless runs.)
## discord.gd is loaded here, not preloaded: it uses the extension's classes, so
## a preload would stop this script compiling, and the game booting, whenever
## the extension fails to load.
func _add_discord() -> void:
	var discord := Control.new()
	discord.name = "Discord"
	discord.set_script(load("res://discord.gd"))
	add_child(discord)


## Puts "Host" or "Client" and the player's name in the window title.
func _show_role(role: String, player_name: String) -> void:
	if options.has_ui():
		get_window().title = LaunchOptions.window_title(
				ProjectSettings.get_setting("application/config/name"), role, player_name)


## A listen host chose Menu on the end screen (a lost PvE game; owner
## 2026-12-08): it stops hosting (its clients see their server go), takes its
## world down and shows the main menu, where it may host or join again.
func _leave_to_menu() -> void:
	$Galaxy.saver.save_now()  # While it is still a server with a world.
	$network.leave()  # Offline first: nothing is sent as the world goes.
	_close_save()
	_back_to_menu()


## A client's server went (closed, or the link was lost): its world goes and
## the main menu shows, with why.
func _on_server_lost() -> void:
	_back_to_menu()
	if options.has_ui() and not options.headless:
		$AcceptDialog.dialog_text = "The connection to the server was lost."
		$AcceptDialog.popup_centered()


func _back_to_menu() -> void:
	$Galaxy.leave_world()
	if options.has_ui():
		get_window().title = ProjectSettings.get_setting("application/config/name")
	if main_menu:
		main_menu.visible = true


func _start_dedicated() -> void:
	_dedicated_server = true
	$Galaxy.max_rewind_ticks = ShotField.ticks_for_ms(options.max_rewind_ms)
	if not $network.start_server(options.game_name, options.password, options.port):
		Log.log(["Failure to activate network. Is port in use?"], Log.MessageType.ERROR)
		get_tree().quit(1)
		return
	$Galaxy.game_name = options.game_name
	if options.scenario:
		$Galaxy.scenario_id = options.scenario
	$Galaxy.empty_pause.enabled = options.pause_when_empty
	if not await _start_world(false):
		Log.log(["No world to serve: the scenario is missing or invalid"], Log.MessageType.ERROR)
		get_tree().quit(1)


func _start_test_server() -> void:
	$Galaxy.max_rewind_ticks = ShotField.ticks_for_ms(options.max_rewind_ms)
	if not $network.host_server("Test Server", "Test Host", options.port):
		Log.log(["Failure to activate network. Is port in use?"], Log.MessageType.ERROR)
		get_tree().quit(1)
		return
	_show_role("Host", "Test Host")
	if options.faction:
		# The host spawns as soon as its world is built, as if picked in the menu;
		# again in each new one (a restart: Galaxy.restart_world).
		$Galaxy.ready_to_spawn.connect(func() -> void:
				$Galaxy.spawns.request_spawn(options.faction, "", options.spawn_at, options.wing))
	$Galaxy.game_name = "Test Server"
	if options.scenario:
		$Galaxy.scenario_id = options.scenario
	if not await _start_world(true):
		Log.log(["No world to host: the scenario or the save is missing or invalid"], Log.MessageType.ERROR)
		get_tree().quit(1)


## Server: continues the world saved at options.save_path() if there is one,
## else starts a new one there (or unsaved, with no save path). Returns false
## when there is no world to serve (logged). A coroutine: see _run_world.
func _start_world(host_plays: bool) -> bool:
	var path := options.save_path()
	if not path.is_empty() and not $Galaxy.saves_world():
		Log.log([$Galaxy.scenario_id, " starts fresh every time: not saved"], Log.MessageType.INFO)
		path = ""
	if path.is_empty():
		return $Galaxy.start_new_world(host_plays)
	var opened := OpenedWorld.open(path)
	if opened.problem:
		Log.log([opened.problem], Log.MessageType.ERROR)
		return false
	if opened.saved and options.scenario and options.scenario != opened.saved.scenario_id:
		Log.log(["--scenario=", options.scenario, " ignored: the saved world is ", opened.saved.scenario_id],
				Log.MessageType.WARNING)
	return await _run_world(opened, host_plays)


## Server: plays [param opened] and saves it from now on: continues its world,
## or starts a new one from Galaxy's scenario. A coroutine: a continued world
## waits for netfox to run, to set its clock (WorldClock).
func _run_world(opened: OpenedWorld, host_plays: bool) -> bool:
	var saved := opened.saved
	if saved and not Galaxy.scenario_saved(saved.scenario_id):
		Log.log(["The save holds ", saved.scenario_id, ", which isn't kept in saves: starting a new world"],
				Log.MessageType.WARNING)
		saved = null
	$Galaxy.saver.store = opened.store
	$Galaxy.saver.interval_seconds = options.autosave_minutes * 60.0
	$Galaxy.saver.ledger_days = options.ledger_days
	$Galaxy.absent.mode = options.absent_players
	$Galaxy.absent.grace_ticks = roundi(options.absent_grace_minutes * 60.0 * NetworkTime.tickrate)
	if saved == null:
		Log.log(["New world, saved to ", opened.path], Log.MessageType.INFO)
		return $Galaxy.start_new_world(host_plays)
	if not NetworkTime.is_initial_sync_done():
		await NetworkTime.after_sync  # It resets the tick to 0 as it starts.
	var game_name: String = $Galaxy.game_name  # The name it is served under now.
	var ok: bool = $Galaxy.continue_world(saved, host_plays)
	$Galaxy.game_name = game_name
	return ok


## Prints the save at [param path] as text (--dump-save); the exit code:
## 0, or 1 when there is no such save or it can't be opened. Never migrates it
## or changes its rows (opening sets WAL mode, as the game does).
func _dump_save(path: String) -> int:
	if not FileAccess.file_exists(path):
		printerr("No save at ", path)
		return 1
	var store := SqliteSaveStore.new()
	if store.open(ProjectSettings.globalize_path(path)) != OK:
		printerr("Can't open the save ", path)
		return 1
	print(SaveDump.text(store))
	store.close()
	return 0


func _start_test_player() -> void:
	if options.faction:
		# Spawn as soon as the server's factions arrive, as if picked in the menu;
		# again in each new world (a restart sends them again).
		$Galaxy.replicator.snapshot_received.connect(func() -> void:
				$Galaxy.spawns.request_spawn(options.faction, "", options.spawn_at, options.wing))
	if options.launch:
		_launch_when_aboard()
	elif options.gun:
		_gun_when_aboard()
	_show_role("Client", options.player_name)
	await get_tree().create_timer(5.0).timeout
	$network.join_game(options.host, options.port, options.player_name, "", "")
	$loading.visible = false


## --launch: press Launch once a HUD with it appears, as a player would: the
## ready room's (a console HUD), or the passenger HUD of a carrier without one.
func _launch_when_aboard() -> void:
	var hud: HudLayer = $Galaxy.hud
	while _launch_hud(hud) == null:
		await get_tree().create_timer(0.5).timeout
	await get_tree().create_timer(1.0).timeout
	# The carrier it launches from, for --dock: the ship it is aboard now.
	var me: Character = $Galaxy.zones.player_character(LocalGameManager.player_id)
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
		var me: Character = $Galaxy.zones.player_character(LocalGameManager.player_id)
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
		character = $Galaxy.zones.player_character(LocalGameManager.player_id)
	var ship := character.current_ship
	await get_tree().create_timer(1.0).timeout
	Log.log(["Test player taking Turret1 on ", ship.name], Log.MessageType.INFO)
	ship.request_console.rpc_id(1, NodePath("Consoles/Turret1"))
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
	var me: Character = $Galaxy.zones.player_character(LocalGameManager.player_id)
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
	while is_inside_tree() and is_instance_valid(ship) and is_instance_valid(gate) and not ship.entry_ride \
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
	if is_instance_valid(ship) and ship.entry_ride:
		Log.log(["Test player crossed the mouth at tick ", ship.entry_ride.start_tick], Log.MessageType.INFO)
	# Into hyperspace: the ship comes out of the blue exit as a new node there.
	var start := Time.get_ticks_msec()
	while is_inside_tree() and Time.get_ticks_msec() - start < 20000:
		# Moved to another zone, the player's character is a new node there.
		var character: Character = $Galaxy.zones.player_character(LocalGameManager.player_id)
		var now: Ship = character.current_ship if character else null
		var zone := System.find_for(now) if now else null
		if now and zone and zone == $Galaxy.zones.hyperspace():
			Log.log(["Test player in ", zone.name, ", riding out: ", now.ride != null], Log.MessageType.INFO)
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
	while is_inside_tree() and is_instance_valid(ship) and not ship.entry_ride:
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
	var character: Character = $Galaxy.zones.player_character(LocalGameManager.player_id)
	var now: Ship = character.current_ship if character else null
	var out := System.find_for(now) if now else null
	Log.log(["Test player came out in ", out.name if out else "?"], Log.MessageType.INFO)


## --dock: asks [param carrier], the ship it launched from, to dock, as the
## comms menu would, and logs each status the server sends.
func _dock_request(carrier: Ship) -> void:
	await get_tree().create_timer(5.0).timeout  # In the fighter by then.
	var me: Character = $Galaxy.zones.player_character(LocalGameManager.player_id)
	if carrier == null or not is_instance_valid(carrier):
		Log.log(["Test player: no carrier to dock with"], Log.MessageType.WARNING)
		return
	Log.log(["Test player asking ", carrier.name, " to dock"], Log.MessageType.INFO)
	carrier.request_docking.rpc_id(1)
	var last := {}
	while is_inside_tree() and me and is_instance_valid(me) and me.current_ship:
		if me.current_ship.dock_status != last:
			last = me.current_ship.dock_status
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


func _start_client() -> void:
	# OpenXR can only start with the engine (it picks the Vulkan device), so the
	# project leaves it off and XR runs only when the engine was started with
	# Godot's own `--xr-mode on`. The game uses XR whenever the engine started it.
	interface = XRServer.find_interface("OpenXR")
	var xr_running := interface != null and interface.is_initialized()
	if xr_running or options.xr or VR_DEBUG:
		if xr_running or (interface and interface.initialize()):
			Log.log(["OpenXR initialised successfully"], Log.MessageType.INFO)
			_vr = true
			get_viewport().use_xr = true
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		else:
			Log.log(["OpenXR is not running. Start the game with --xr-mode on,",
					"with the headset connected and an OpenXR runtime (e.g. SteamVR) active."], Log.MessageType.ERROR)
			get_tree().quit(1)
			return
	else:
		Log.log(["Resolution: ", PlayerConfig.get_config("graphics", "resolution_x")], Log.MessageType.INFO)
	$loading.load_scene("res://title_screen.tscn", get_tree().root, true, true)
	main_menu.visible = true


func end_title_sequence() -> void:
	Log.log(["Trying to end title"], Log.MessageType.INFO)
	if get_parent().has_node("title screen"):
		Log.log(["Ending Title"], Log.MessageType.INFO)
		get_parent().get_node("title screen").queue_free()
	if main_menu:
		main_menu.visible = false
	

func _on_network_connection_succeeded():
	Log.log(["Connection Succeded"], Log.MessageType.INFO)
	end_title_sequence()


## New Game: hosts a new world. One whose scenario is kept in saves gets a save
## named after the game, never over another (#43); none with --no-save.
func _on_main_menu_new_game(game_name, player_name, port, server_password, player_password,
		scenario_id := Galaxy.DEFAULT_SCENARIO):
	if _in_a_game():
		return
	var saved := Galaxy.scenario_saved(scenario_id) and not options.no_save
	var problem := WorldList.new_name_problem(options.worlds_dir(), game_name) if saved else ""
	if problem:
		_tell(problem)
		return
	if not _host(game_name, player_name, port, server_password, player_password):
		return
	$Galaxy.scenario_id = scenario_id  # The host's Game Type.
	if not saved:
		_check_hosted($Galaxy.start_new_world(true))
		return
	# Opened only once hosting worked, so a port in use leaves no empty save.
	var opened := OpenedWorld.open(_world_path(WorldList.name_for(game_name)))
	if opened.problem:
		_stop_hosting(opened.problem)
		return
	main_menu.load_page.playing = WorldList.name_for(game_name)
	_check_hosted(await _run_world(opened, true))


## Load Game's Continue: hosts [param world] from its save, under the name and
## with the scenario it was saved with. The host logs in to it as a player
## does: a callsign it knows needs its password.
func _on_continue_game(world: String, player_name: String, port: int, server_password: String,
		player_password: String) -> void:
	if _in_a_game():
		return
	if options.no_save:  # Playing it would write to it.
		_tell("The game was started with --no-save: saved worlds can't be continued.")
		return
	var path := _world_path(world)
	if not FileAccess.file_exists(path):
		_tell("The saved world \"%s\" is gone." % world)
		main_menu.load_page.refresh()
		return
	var opened := OpenedWorld.open(path)
	if opened.problem or opened.saved == null:
		_tell(opened.problem if opened.problem else "The save \"%s\" holds no world." % world)
		opened.close()
		main_menu.load_page.refresh()  # It may be in use by now.
		return
	if opened.saved.players.log_in(player_name, player_password) == PlayerRecords.REFUSED:
		_tell("Wrong player password: this world already knows \"%s\"." % player_name)
		opened.close()
		return
	# Its logins now, not when the world is built: hosting logs the host in, and
	# they must get the player ID they have there.
	$Galaxy.state.players = opened.saved.players
	if not _host(opened.saved.game_name, player_name, port, server_password, player_password):
		$Galaxy.state.players = PlayerRecords.new()
		opened.close()
		return
	main_menu.load_page.playing = world
	_check_hosted(await _run_world(opened, true))


func _world_path(world: String) -> String:
	return options.worlds_dir().path_join(world + WorldList.EXTENSION)


## Hosts a game from the menu and leaves the title screen; false (the player
## was told) when it can't, e.g. the port is in use. Its world comes after:
## offline, this machine would count as the server of one nobody can join.
func _host(game_name: String, player_name: String, port: int, server_password: String,
		player_password: String) -> bool:
	$Galaxy.max_rewind_ticks = ShotField.ticks_for_ms(options.max_rewind_ms)
	if not $network.host_server(game_name, player_name, port, server_password, player_password):
		return false
	_show_role("Host", player_name)
	end_title_sequence()
	$Galaxy.game_name = game_name
	return true


func _check_hosted(ok: bool) -> void:
	if not ok:
		_stop_hosting("The world could not be started (see the log).")


func _stop_hosting(why: String) -> void:
	$network.leave()
	_close_save()
	_back_to_menu()
	_tell(why)


## The menu opens during play too: hosting then would take the running game's
## connection and save away. Tells the player so.
func _in_a_game() -> bool:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	_tell("You are already in a game. Exit it first.")
	return true


## Lets go of the hosted world's save, so another can be hosted in this run.
func _close_save() -> void:
	var store: SaveStore = $Galaxy.saver.store
	$Galaxy.saver.store = null
	if store:
		store.close()
	if main_menu:
		main_menu.load_page.playing = ""


func _tell(text: String) -> void:
	$AcceptDialog.dialog_text = text
	$AcceptDialog.popup_centered()


func _on_network_auth_failed(peer: Variant, reason: String) -> void:
	$AcceptDialog.dialog_text = reason
	$AcceptDialog.popup_centered()
