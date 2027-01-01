class_name HudLayer
extends CanvasLayer
## The local player's HUD, drawn in the main window above the viewed zone.
##
## Zone SubViewports don't render (see ZoneView), so 2D UI placed inside a ship
## would never be seen. HUDs live here instead, created client-side and only for
## the local player. Each one belongs to where the player is:
## - passenger: aboard a capital ship or space station (Launch).
## - console: sitting at a console. The console's [member Console.hud_scene],
##   so a turret and a pilot seat can look different.
## - targeting: aboard any ship. Contact brackets and lead indicator, as the
##   player's console or else their ship presents them (update_targeting).
## In-world 3D displays, like Starfury cockpit screens, stay in the ship; they run
## only in the one the player is aboard (CockpitDisplays).
##
## Each HUD belongs to a node (its ship or console) and goes away when that node
## leaves the tree, so a destroyed ship never leaves its HUD behind.
##
## XR will show this layer on a panel in front of the view (not done yet).

const PassengerHudScene := preload("res://ui/capital/capital_ui.tscn")


## One HUD on screen and the node it belongs to.
class Slot:
	var hud: Control
	var owner: Node


## The player's selected ship (T): ContactBrackets frames it, CommsMenu talks to it.
var targets := TargetSelector.new()

## Help for new players, bottom right.
var help := HelpPanel.new()

## Controllers: comms and the ship's switches, or the wing's orders, while its button is held.
var radial := RadialMenu.new()

## The map of hyperspace, on its key.
var star_map := StarMapScreen.new()

## The targeting HUD on screen, or null.
var targeting: Control
var _targeting_scene: PackedScene  # What it was made from.
var _aboard: Ship  # Whose cockpit displays are on.

var _passenger := Slot.new()
var _console := Slot.new()

## The passenger HUD on screen, or null.
var passenger: Control:
	get:
		return _passenger.hud
## The console HUD on screen, or null.
var console_hud: Control:
	get:
		return _console.hud


func _init() -> void:
	name = "HudLayer"
	layer = 1  # Below the join menu (Galaxy's CanvasLayer is 2).
	add_child(ObjectivesPanel.new())  # The player's objectives: accept, drop.
	add_child(_left_column())  # The consoles aboard, then who may use them.
	add_child(targets)
	add_child(PriorityIndicator.new())  # The captain's priority target, shipwide.
	var comms := CommsMenu.new()  # C: talk to the target (request docking).
	comms.selector = targets
	add_child(comms)
	var wing := WingMenu.new()  # G: summon a wing, give it orders.
	wing.selector = targets
	wing.picked.connect(func(_option: Dictionary) -> void: help.note_picked("wing"))
	add_child(wing)
	# They open in the same place and use the same number keys: opening one closes the other.
	comms.visibility_changed.connect(func() -> void:
			if comms.visible:
				wing.close())
	wing.visibility_changed.connect(func() -> void:
			if wing.visible:
				comms.visible = false)
	radial.selector = targets
	radial.comms = comms
	radial.picked.connect(help.note_picked)
	add_child(radial)
	add_child(DockStatusLabel.new())  # Cleared, waiting, denied.
	add_child(CommsReplyLabel.new())  # Other comms answers: a jump gate's refusal.
	add_child(LostLabel.new())  # Lost in hyperspace: how long is left.
	add_child(BalanceLabel.new())  # The player's own money, always.
	add_child(MeritLabel.new())  # And their merit: earned, at risk, or toward the next rank.
	add_child(DamagePanel.new())  # Flying: what of the ship is damaged.
	add_child(DamageNotice.new())  # And what was just hit or lost.
	add_child(help)  # New players: the controls useful now (#99).
	add_child(SupplyLabel.new())  # Aboard something short of food or water.
	var trade := TradeScreen.new()  # At a Trade console, or opened at a docked helm.
	trade.traded.connect(help.steps.traded)
	add_child(trade.opener)
	add_child(trade)
	add_child(star_map)
	add_child(WaveCountdownLabel.new())  # PvE: the next enemy wave.
	add_child(CockpitFlash.new())  # White going into hyperspace, over everything here.
	add_child(EndScreen.new())  # The game is over (PvE): over everything.


## The console list (take, leave) and, under it, the access panel (who is
## captain, who may use the consoles), stacked in one column at the top-left,
## so a long list (the Hyperion's) pushes the access panel down, never under it.
## Anchors and offsets are set together: set_anchors_preset alone keeps a
## control's rectangle, which left both panels at (0, 0), one over the other
## (owner's screenshot, 2026-12-22).
static func _left_column() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.name = "LeftColumn"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	column.offset_left = 16.0
	column.offset_top = 16.0
	column.offset_right = 296.0  # 280 px wide.
	column.add_theme_constant_override("separation", 16)
	column.add_child(ConsolePanel.new())
	column.add_child(AccessPanel.new())
	column.add_child(LeaderPanel.new())  # A faction's leader: its share and cargo limit.
	column.add_child(CargoDeskPanel.new())  # A station's commander: NPC cargo runs on or off.
	column.add_child(WingList.new())  # The player's wing: who, how far, hull, order.
	return column


func _ready() -> void:
	set_process(DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	update_targeting()


## The targeting HUD for [param me]: their console's, else their ship's, else
## none.
static func targeting_scene_for(me: Character) -> PackedScene:
	if me == null:
		return null
	if me.current_console and me.current_console.targeting_hud_scene:
		return me.current_console.targeting_hud_scene
	return me.current_ship.targeting_hud_scene if me.current_ship else null


## Shows the targeting HUD the local player should have now, and runs the cockpit
## displays of the ship they are aboard. Asked each frame, not told: seats are
## replicated, so a client sees every change by itself.
func update_targeting() -> void:
	var galaxy := Galaxy.find_for(self)
	var me := galaxy.zones.player_character(LocalGameManager.player_id) if galaxy else null
	_run_displays_of(me.current_ship if me else null)
	var scene := targeting_scene_for(me)
	if scene == _targeting_scene:
		return
	_targeting_scene = scene
	if targeting:
		targeting.queue_free()
		targeting = null
	if scene:
		targeting = scene.instantiate()
		add_child(targeting)
		move_child(targeting, 0)  # Under the panels and menus.


func _run_displays_of(ship: Ship) -> void:
	if is_instance_valid(_aboard):
		if _aboard == ship:
			return
		_aboard.displays.switch(false)
	_aboard = ship
	if ship:
		ship.displays.switch(true)


## Shows the passenger HUD for [param ship]. Pressing Launch calls
## [param on_launch]. Replaces any passenger HUD already shown.
func show_passenger(ship: Node, on_launch: Callable) -> void:
	var hud: Control = PassengerHudScene.instantiate()
	hud.request_launch.connect(on_launch)
	_show(_passenger, ship, hud)


## Hides the passenger HUD if it belongs to [param ship].
func hide_passenger(ship: Node) -> void:
	_hide(_passenger, ship)


## Shows [param scene] as the HUD for [param console], replacing any console
## HUD. A null scene (a console without a HUD) just clears the old one. If the
## HUD's root has bind_console(console), it is called before it is shown.
func show_console(console: Node, scene: PackedScene) -> void:
	if scene == null:
		_clear(_console)
		return
	var hud: Control = scene.instantiate()
	if hud.has_method("bind_console"):
		hud.bind_console(console)
	_show(_console, console, hud)


## Hides the console HUD if it belongs to [param console].
func hide_console(console: Node) -> void:
	_hide(_console, console)


func _show(slot: Slot, owner_node: Node, hud: Control) -> void:
	_clear(slot)
	slot.hud = hud
	slot.owner = owner_node
	add_child(hud)
	move_child(hud, get_node("TradeOpener").get_index())  # Under the trade screen, over the panels before it.
	owner_node.tree_exiting.connect(_clear.bind(slot), CONNECT_ONE_SHOT)


func _hide(slot: Slot, owner_node: Node) -> void:
	if owner_node == slot.owner:
		_clear(slot)


func _clear(slot: Slot) -> void:
	if slot.owner and is_instance_valid(slot.owner):
		var on_exit := _clear.bind(slot)
		if slot.owner.tree_exiting.is_connected(on_exit):
			slot.owner.tree_exiting.disconnect(on_exit)
	slot.owner = null
	if slot.hud:
		slot.hud.queue_free()
		slot.hud = null
