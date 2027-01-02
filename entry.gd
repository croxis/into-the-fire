extends Node

var _dedicated_server := false
var _started_msec := 0  # When the dedicated server started: its uptime counts from here.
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
		LeaderCommands.new(galaxy),  # faction_leader: the host appoints a faction's leader.
		ScoreCommands.new(galaxy),  # faction_score: shows and sets the scores factions share.
		WingCommands.new(galaxy),  # wing, to join one too; player_rank, for playtests.
	]
	for commands in console_commands:
		commands.register()


func _ready():
	var args := OS.get_cmdline_args()
	options = LaunchOptions.parse(args,
			DisplayServer.get_name() == "headless", OS.has_feature("dedicated_server"))
	# A dedicated server starts with server.cfg's settings; the command line overrides them.
	# Not for --dump-save, which only reads a save.
	var config_problems := PackedStringArray()
	var config_error := OK
	if options.mode == LaunchOptions.Mode.DEDICATED and options.dump_save.is_empty():
		var config_path := options.config_path
		if config_path.is_empty():
			config_path = ServerConfig.default_path(not OS.has_feature("editor"),
					OS.get_executable_path(), ProjectSettings.globalize_path("res://"))
		if not FileAccess.file_exists(config_path):
			# First start: write the file, then stop before any world is built, so the
			# operator reviews the settings first.
			config_error = ServerConfig.write_default_if_missing(config_path)
			if config_error == OK:
				Log.log(["server.cfg created. Review settings before running again"], Log.MessageType.INFO)
				get_tree().quit(0)
				return
		else:
			# An existing file: add the settings it is missing, then stop for review.
			var added := ServerConfig.add_missing(config_path)
			if added.error != OK:
				config_error = added.error
			elif not added.added.is_empty():
				Log.log(["Added to server.cfg: ", ", ".join(added.added)], Log.MessageType.INFO)
				Log.log(["New options added to server.cfg. Review them before running again"], Log.MessageType.INFO)
				get_tree().quit(0)
				return
		var config := ServerConfig.read(config_path)
		config_problems = config.problems
		options = LaunchOptions.parse(config.flags + args,
				DisplayServer.get_name() == "headless", OS.has_feature("dedicated_server"))
		options.config_path = config_path
	Log.shown_detail = options.log_detail
	Log.log(["Launch: ", options], Log.MessageType.INFO)
	Log.log([Log.clock_line(Time.get_datetime_dict_from_system(), Time.get_time_zone_from_system().bias)],
			Log.MessageType.INFO)
	if options.mode == LaunchOptions.Mode.DEDICATED and options.dump_save.is_empty():
		if config_error != OK:
			Log.log(["Could not write ", options.config_path, ": ", error_string(config_error)],
					Log.MessageType.WARNING)
		for problem in config_problems:
			Log.log(["server.cfg: ", problem], Log.MessageType.WARNING)
		Log.log(["Server settings: ", options.config_path], Log.MessageType.INFO)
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
	$Galaxy.zone_stepper.quiet_ticks = options.quiet_ticks  # Whoever hosts: a client slows nothing.
	$Galaxy.merit.rate = options.merit_rate
	$network.server_lost.connect(_on_server_lost)
	$network.certificate_changed.connect(_on_certificate_changed)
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
	_started_msec = Time.get_ticks_msec()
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
		return
	if options.wants_discord_bot():
		_start_discord_bot()
	if not options.discord_webhook_file.is_empty():
		_start_discord_webhook()


## The Discord bot (boot/discord_admin.gd), when server.cfg or the flags give it a token file.
func _start_discord_bot() -> void:
	var token := DiscordAdmin.read_token(options.discord_token_file)
	if token.is_empty():
		Log.log(["Discord bot: no token in ", options.discord_token_file, ", so it is not started"],
				Log.MessageType.WARNING)
		return
	var admin := DiscordAdmin.new()
	admin.name = "DiscordAdmin"
	add_child(admin)
	admin.start(token, options.discord_guild, options.discord_admins,
			{DiscordAdmin.STATUS_COMMAND: func(_options: Dictionary) -> String: return _discord_status(),
			DiscordAdmin.LEADER_COMMAND: func(options: Dictionary) -> String:
				return FactionLeaders.appoint($Galaxy, str(options.get("faction", "")),
						str(options.get("player", "")))})


## The Discord webhook (boot/discord_webhook.gd): the start message, and the join, leave
## and pause events, when server.cfg or the flags give it a URL file.
func _start_discord_webhook() -> void:
	var url := DiscordWebhook.read_url(options.discord_webhook_file)
	if url.is_empty():
		Log.log(["Discord webhook: no valid URL in ", options.discord_webhook_file,
				", so no events are posted"], Log.MessageType.WARNING)
		return
	var hook := DiscordWebhook.new()
	hook.name = "DiscordWebhook"
	add_child(hook)
	hook.start(url)
	$network.player_joined.connect(func(player_name: String, returning: bool) -> void:
		hook.post(ServerInfo.joined_text(player_name, returning)))
	$network.player_left.connect(func(player_name: String) -> void:
		hook.post(ServerInfo.left_text(player_name)))
	$Galaxy.empty_pause.world_paused.connect(func() -> void: hook.post(ServerInfo.paused_text()))
	hook.post("Server started.\n" + _discord_status())


## /status: the address, players, uptime and world time. The webhook's start message shows the same.
func _discord_status() -> String:
	return ServerInfo.status_block($Galaxy.game_name, options.world, options.public_address,
			_players_online(), roundi((Time.get_ticks_msec() - _started_msec) / 1000.0),
			NetworkTime.tick / NetworkTime.tickrate, get_tree().paused)


func _players_online() -> int:
	return $Galaxy/Players.online_count()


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
	var run := TestPlayerRun.for_options(options, $Galaxy)
	if run:
		add_child(run)
	_show_role("Client", options.player_name)
	await get_tree().create_timer(5.0).timeout
	$network.join_game(options.host, options.port, options.player_name, "", "")
	$loading.visible = false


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
		Log.log(["Resolution: ", PlayerConfig.get_config("graphics", "resolution_x", 0)], Log.MessageType.INFO)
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


## The server the player is joining shows another certificate than before: whether to trust it is
## their choice, and Cancel is the easy one.
func _on_certificate_changed(server: String) -> void:
	if not options.has_ui() or options.headless:
		return
	var ask := ConfirmationDialog.new()
	ask.title = "This server's certificate has changed"
	ask.dialog_text = $network.certificate_changed_text(server)
	ask.dialog_autowrap = true
	ask.min_size = Vector2i(560, 0)
	ask.ok_button_text = "Trust the new one"
	ask.confirmed.connect($network.trust_and_join_again)
	ask.visibility_changed.connect(func() -> void:
			if not ask.visible:
				ask.queue_free())
	add_child(ask)
	ask.popup_centered()
	ask.get_cancel_button().grab_focus()
