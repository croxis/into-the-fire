class_name FighterRacks
extends SpaceObjectComponent
## A carrier's fighters on their racks (#58; owner, 2026-12-22): one model of
## [member craft_id] for each one in its hangars (ShipStorage), for looks only.
## Nothing here is solid, flies or can be shot; launches still leave from the bay.
##
## Its Marker3D children are the racks, filled in scene order (on the outer and
## middle rings each goes with the one opposite, so a half-empty carrier looks
## even); more ships than racks stay inside unseen.
##
## A client doesn't know what a hangar holds, so it is sent the number, and no
## more than there are racks. The server counts afresh whenever its synchronizer
## reads component_state, so whatever changes the hangar (a launch, a dock, a
## sale, a replacement, a loaded save) shows with nothing to tell this about it.
##
## One MultiMesh draws them all: a draw call for each of the fighter's 15
## materials, not for each of 315 surfaces.

## The ship shown, by content ID. Others in the hangar (shuttles) are not.
@export var craft_id: StringName
## Its model: a scene with one mesh. Only its looks, not the ship's scene.
@export var model: PackedScene
## How far off they are drawn, in metres: at 10 km a fighter is 2 pixels.
@export var draw_distance := 10_000.0

## How many are on their racks, as this machine shows it.
var shown := 0
## What draws them; null on a machine that doesn't (a headless server).
var models: MultiMeshInstance3D


func _ready() -> void:
	set_process(false)
	if DisplayServer.get_name() != "headless":
		make_models()


## The racks, in the order they are filled.
func places() -> Array[Marker3D]:
	var out: Array[Marker3D] = []
	for child in get_children():
		if child is Marker3D:
			out.append(child)
	return out


## Server: how many ships its racks hold now. An arena builds a new fighter at
## each launch (RespawnRules.unlimited_craft), so its hangar's stock says
## nothing: there every rack is full but those of the ships it has out.
func count() -> int:
	var racks := places().size()
	var carrier := object as Ship
	if carrier == null:
		return 0
	var stored := 0
	var out := 0
	for hangar in ShipStorage.all_of(carrier):
		out += hangar.based_out().size()
		for record in hangar.stored():
			if record.content_id == craft_id:
				stored += 1
	if RespawnRules.unlimited_for(carrier) and carrier.launch_ship_id == craft_id:
		return maxi(racks - out, 0)
	return mini(stored, racks)


func get_state() -> Variant:
	return count()


func apply_state(state: Variant) -> void:
	if state is int:
		_show(state)


## Makes what draws them. Called by _ready where it draws; tests call it directly.
func make_models() -> void:
	if models or model == null:
		return
	var looks := model.instantiate()
	var found := looks.find_children("*", "MeshInstance3D", true, false)
	var source := (looks if looks is MeshInstance3D else found.front() if found else null) as MeshInstance3D
	if source:
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = source.mesh
		var racks := places()
		multimesh.instance_count = racks.size()
		for i in racks.size():
			multimesh.set_instance_transform(i, racks[i].transform)
		models = MultiMeshInstance3D.new()
		models.name = &"Models"
		models.multimesh = multimesh
		models.visibility_range_end = draw_distance
		add_child(models)
		_show(shown)
		# A host that plays is sent nothing: it looks for itself.
		set_process(not multiplayer.has_multiplayer_peer() or multiplayer.is_server())
	looks.free()


func _process(_delta: float) -> void:
	var now := count()
	if now != shown:
		_show(now)


func _show(number: int) -> void:
	shown = clampi(number, 0, places().size())
	if models:
		models.multimesh.visible_instance_count = shown
		models.visible = shown > 0
