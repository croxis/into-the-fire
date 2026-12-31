class_name OpenedWorld
extends RefCounted
## A world's save opened to be played (#43): a new one, one to continue, or why
## it can't be. Entry opens one before a server or the menu's host starts.

var path := ""
## Its database, for WorldSaver; null when there is a problem (closed again, so
## nothing can overwrite what it holds).
var store: SaveStore
## The world to continue; null for a new one.
var saved: WorldSave.Saved
## Why it can't be played; empty when it can.
var problem := ""


## Opens the save at [param at], making it, with its folder, if new, and
## bringing an older one up to this format (WorldSave.migrate, after a backup).
## One too old or too new (WorldSave.refusal) is refused with its file untouched.
## Refused while another process plays it: both would save over each other.
static func open(at: String) -> OpenedWorld:
	var out := OpenedWorld.new()
	out.path = at
	var refusal := _refusal(at, SqliteSaveStore.version_in_file(at))
	if refusal:  # Before it is opened, which would change its files.
		out.problem = refusal
		return out
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(at.get_base_dir()))
	var database := SqliteSaveStore.new()
	var err := database.open(ProjectSettings.globalize_path(at), true)
	if err == ERR_BUSY:
		out.problem = ("The save %s is in use: another server or game on this machine is running that world."
				+ " Stop it first, or choose another world") % at
		return out
	if err != OK:
		out.problem = "Can't open the save %s: %s" % [at, error_string(err)]
		return out
	out.store = database
	refusal = _refusal(at, database.get_version())  # Its log may know better.
	if refusal:
		return out._refuse(refusal)
	if WorldSave.migrate(database, at) != OK:  # Logged; the save is left as it was.
		return out._refuse("The save %s could not be brought up to format %d" % [at, WorldSave.FORMAT_VERSION])
	out.saved = WorldSave.load_from(database)
	if out.saved and not Content.registry.has(out.saved.scenario_id):
		# Its mod is gone. A new world here would overwrite it (owner, #40).
		return out._refuse(("The save %s holds scenario %s, which no loaded mod has:"
				+ " not loaded, nor overwritten (another --world starts a new one)") % [at, out.saved.scenario_id])
	return out


## Why the save at [param at], of format [param version], can't be played, or "".
static func _refusal(at: String, version: int) -> String:
	var why := WorldSave.refusal(version)
	return "The save %s can't be played: %s. It is left as it is; start a new world under another name" % [
			at, why[0].to_lower() + why.substr(1)] if why else ""


func close() -> void:
	if store:
		store.close()
	store = null


func _refuse(why: String) -> OpenedWorld:
	problem = why
	saved = null
	close()
	return self
