extends MultiplayerSpawner

const CREW_SCENE = preload("res://characters/character.tscn")

func _init() -> void:
	spawn_function = _spawn_crew


func _spawn_crew(data: Dictionary) -> Character:
	var crew: Character = CREW_SCENE.instantiate()
	crew.restore(data)
	crew.get_node("InputsSync").set_multiplayer_authority(data["multiplayer_id"])
	if multiplayer.is_server():
		# Godot copies data for the clients after this returns (_track), so what
		# board takes out of it is never sent.
		Transponder.board(crew, get_parent() as Ship, data)
	return crew
