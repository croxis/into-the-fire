class_name CommsMenu
extends VBoxContainer
## Client: the comms menu (C; deck control slice 3, owner 2026-11-30): what the
## player can say to their selected target (TargetSelector). For now: a carrier
## of their side, Request docking, or Cancel docking request once asked; the
## station or capital ship theirs is docked with, Go aboard and (the pilot)
## Request departure; a station or capital ship of their side, Request escort or Send
## escort home (the pilot; EscortRequest); a jump gate, Request jump (JumpGateControl; it opens itself if the server agrees);
## dumped cargo, Pick up (the pilot; DumpedCargo);
## anyone else, nothing to say. Pick an option by clicking it or its number key;
## C again closes it. Requests go to the server (Ship.comms.request_docking,
## cancel_docking), which checks them; the answer comes back as the ship's
## dock_status (DockStatusLabel shows it).

## Emitted when an option is picked: its action ("request_docking",
## "cancel_docking", "request_departure", "request_crossing", "request_jump",
## "pick_up_cargo", "request_escort", "cancel_escort") and the target it
## is for.
signal option_chosen(action: String, target: SpaceObject)

var selector: TargetSelector
var _galaxy: Galaxy
var _options: Array[Dictionary] = []
var _speaker: Character  # Who the menu is open for.


func _init() -> void:
	name = "CommsMenu"
	visible = false


func _ready() -> void:
	# Upper middle of the screen, out of the reticle's way.
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_top = 80.0
	offset_left = -160.0
	offset_right = 160.0
	_galaxy = Galaxy.find_for(self)
	option_chosen.connect(_send)
	if selector:
		selector.target_changed.connect(_on_target_changed)


func _unhandled_input(event: InputEvent) -> void:
	# It stays open behind the main menu, where its keys must do nothing.
	var main_menu := get_tree().get_first_node_in_group(RadialMenu.MENU_GROUP) as Control
	if main_menu and main_menu.is_visible_in_tree():
		return
	# The action ignores modifiers, so Shift+C or Ctrl+C is not comms.
	if event.is_action_pressed("comms") and not _modified(event):
		toggle()
		get_viewport().set_input_as_handled()
	elif visible and event is InputEventKey and event.pressed and not event.echo and _me() != null:
		var n := (event as InputEventKey).keycode - KEY_1
		if n >= 0 and n < 9 and n < _options.size():
			choose(n)
			get_viewport().set_input_as_handled()


static func _modified(event: InputEvent) -> bool:
	var k := event as InputEventWithModifiers
	return k != null and (k.shift_pressed or k.ctrl_pressed or k.alt_pressed or k.meta_pressed)


## The local player's character, or null.
func _me() -> Character:
	return _galaxy.zones.player_character(LocalGameManager.player_id) if _galaxy else null


func toggle() -> void:
	if visible:
		visible = false
		return
	show_for(_me(), selector.target() if selector else null)


## The target changed: while the menu is open, it now talks to the new one.
func _on_target_changed(ship: SpaceObject) -> void:
	if not visible:
		return
	# The speaker can be freed while the menu is open (a ship destroyed, a
	# character removed): then there is no one left to say it, so close.
	if not is_instance_valid(_speaker):
		visible = false
		return
	show_for(_speaker, ship)


## Opens the menu with what [param me] can say to [param target].
func show_for(me: Character, target: SpaceObject) -> void:
	_speaker = me
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_options = options_for(me, target)
	var title := Label.new()
	title.text = "Comms: %s" % target.name if target else "Comms: no target (T to select one)"
	add_child(title)
	for i in _options.size():
		var o: Dictionary = _options[i]
		var button := Button.new()
		button.text = "%d. %s" % [i + 1, o.text]
		button.disabled = o.action == ""
		button.focus_mode = Control.FOCUS_NONE  # Keys stay with flying.
		var index := i
		button.pressed.connect(func() -> void: choose(index))
		add_child(button)
	set_meta(&"target", weakref(target) if target else null)
	visible = true


## Picks option [param index] and closes the menu.
func choose(index: int) -> void:
	var o: Dictionary = _options[index]
	visible = false
	var w: WeakRef = get_meta(&"target", null)
	var target: SpaceObject = w.get_ref() if w else null
	if o.action and target:
		option_chosen.emit(o.action, target)


## [param me] says [param action] (one of options_for) to [param target], without the
## menu: the radial menu's way.
func say(me: Character, action: String, target: SpaceObject) -> void:
	if target == null:
		return  # Gone as they spoke.
	_speaker = me
	option_chosen.emit(action, target)


func _send(action: String, target: SpaceObject) -> void:
	if action == "request_jump":
		var gate: JumpGateControl = target.get_component(JumpGateControl)
		if gate:
			gate.request_jump.rpc_id(1)
		return
	if action == "pick_up_cargo":
		var dumped: DumpedCargo = target.get_component(DumpedCargo)
		if dumped:
			dumped.request_pickup.rpc_id(1)
		return
	var ship := target as Ship
	if ship == null:
		return
	match action:
		"request_docking":
			ship.comms.request_docking.rpc_id(1)
		"cancel_docking":
			ship.comms.cancel_docking.rpc_id(1)
		"request_escort":
			ship.comms.request_escort.rpc_id(1)
		"cancel_escort":
			ship.comms.cancel_escort.rpc_id(1)
		"request_departure", "request_crossing":
			var own := _speaker.current_ship if is_instance_valid(_speaker) else null
			var docking := CapitalDocking.of_pair(own, ship)
			if docking and action == "request_departure":
				docking.request_departure.rpc_id(1)
			elif docking:
				docking.request_crossing.rpc_id(1)


## What [param me] can say to [param target]: [{text, action}], action "" for
## nothing to do.
static func options_for(me: Character, target: SpaceObject) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var own := me.current_ship if me else null
	var docking := CapitalDocking.of_pair(own, target as Ship) if target is Ship and own else null
	if docking:
		if docking.is_leaving():
			out.append({"text": "Leaving dock", "action": ""})
		else:
			if DockingPolicy.piloted_by(me) == docking.object:
				out.append({"text": "Request departure", "action": "request_departure"})
			out.append({"text": "Go aboard", "action": "request_crossing"})
	elif target is Ship and own and own != target and is_carrier_for(target, own):
		var asked: Dictionary = own.comms.dock_status
		if asked.get("carrier", -1) == target.ship_id and asked.get("state", "") in ["waiting", "cleared"]:
			out.append({"text": "Cancel docking request", "action": "cancel_docking"})
		else:
			out.append({"text": "Request docking", "action": "request_docking"})
	if docking == null and target is Ship and own and own != target and DockingPolicy.piloted_by(me) == own:
		var station := target as Ship
		if own.comms.escort_from == station.ship_id:
			out.append({"text": "Send escort home", "action": "cancel_escort"})
		elif (station.is_station or station.is_capital) and station.has_launch_bays() \
				and station.faction and own.faction and DockingPolicy.same_side(station, own):
			out.append({"text": "Request escort", "action": "request_escort"})
	var gate: JumpGateControl = target.get_component(JumpGateControl) if target and own else null
	if gate:
		var drive: JumpDrive = target.get_component(JumpDrive)
		if drive and drive.target == TimedEffect.Target.OPEN:
			out.append({"text": "Jump point open", "action": ""})
		else:
			out.append({"text": "Request jump", "action": "request_jump"})
	var dumped: DumpedCargo = target.get_component(DumpedCargo) if target and own else null
	if dumped and DockingPolicy.piloted_by(me) == own:
		out.append({"text": "Pick up %s" % DumpedCargo.describe(dumped.goods_seen()), "action": "pick_up_cargo"})
	if out.is_empty():
		out.append({"text": "Nothing to say", "action": ""})
	return out


## Whether [param carrier] takes ships like [param ship] from its side: a
## small ship of any side not hostile to it (Q6), a capital of its own (the
## server checks again: DockingPolicy.request_refusal).
static func is_carrier_for(carrier: Ship, ship: Ship) -> bool:
	if not carrier.accepts_docking or ship.is_docked() \
			or DockingPolicy.berths_for(carrier, ship).is_empty():
		return false
	var a := carrier.faction
	var b := ship.faction_to(a)
	if a == null or b == null:
		return false
	return not Hostility.attacks(a, b, carrier) if not ship.is_capital else a.top_faction == b.top_faction
