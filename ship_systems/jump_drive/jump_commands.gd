class_name JumpCommands
extends RefCounted
## Debug console commands (LimboConsole, the ` key): open and close jump gates
## by hand. The server decides, so they work only where the world is hosted
## (a dedicated server's console, or --testserver).

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the commands to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(jump_open, "jump_open", "Open a jump gate [name] (host only)")
	LimboConsole.register_command(jump_close, "jump_close", "Close a jump gate [name] (host only)")
	LimboConsole.register_command(jump_exit, "jump_exit",
			"Open a jump gate's blue exit vortex, as if ships were coming out of hyperspace [name] (host only)")


## Opens the gate named [param gate_name], or the first gate when empty.
func jump_open(gate_name: String = "") -> bool:
	var drive := _find(gate_name)
	return drive != null and _done(drive.open(), "Opening ", drive)


## Opens the gate named [param gate_name] (or the first) as an exit: the blue
## vortex ships come out of hyperspace through. Until hyperspace exists, only
## this makes one.
func jump_exit(gate_name: String = "") -> bool:
	var drive := _find(gate_name)
	return drive != null and _done(drive.open(NetworkTime.tick, JumpVortex.Direction.EXIT), "Opening an exit at ", drive)


## Closes the gate named [param gate_name], or the first open gate when empty.
func jump_close(gate_name: String = "") -> bool:
	var drive := _find(gate_name, true)
	return drive != null and _done(drive.close(), "Closing ", drive)


func _find(gate_name: String, open_only := false) -> JumpDrive:
	if not _galaxy.multiplayer.is_server():
		_say("Only the host can open and close gates", true)
		return null
	for system in _galaxy.zones.systems():
		for o in system.get_objects():
			var drive: JumpDrive = o.get_component(JumpDrive)
			if drive == null or (gate_name and String(o.name) != gate_name) \
					or (open_only and not gate_name and drive.target != TimedEffect.Target.OPEN):
				continue
			return drive
	_say("No jump gate " + (gate_name if gate_name else "here"), true)
	return null


func _done(ok: bool, what: String, drive: JumpDrive) -> bool:
	_say(what + String(drive.object.name) if ok else "Refused: " + String(drive.object.name)
			+ " (already that way, recharging, or a ship is in its vortex)", not ok)
	return ok


func _say(text: String, problem: bool) -> void:
	if problem:
		LimboConsole.warn(text)
	else:
		LimboConsole.info(text)
