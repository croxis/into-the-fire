class_name WingList
extends Control
## Client: the player's wing, in the HUD's left column (#114): for each wingman a number, their name, how far
## off they are, their hull and their order. The number is on their ship's mark too (ContactBrackets)
## and in the wing menu. In somebody else's wing its leader comes first, as "L".
##
## Who and what order: the server's word (WingRoster). Hull and distance: from the ships this machine
## knows, so one it has no sight of (out of sensor range, in another system) is "no contact".

const INTERVAL := 0.25
const ROW := 42.0
const TITLE := 26.0
const PADDING := 8.0
const BAR := Vector2(64.0, 8.0)
const BADGE := 20.0
const FONT_SIZE := 16
const SMALL := 14
const BACKGROUND := Color(0.0, 0.0, 0.0, 0.7)
const TITLE_COLOR := Color(1, 1, 1, 0.7)
const TEXT_COLOR := Color(1, 1, 1, 0.92)
const DIM_COLOR := Color(1, 1, 1, 0.65)

var _galaxy: Galaxy
var _since := 0.0
var _rows: Array[Dictionary] = []
var _title := ""


func _init() -> void:
	name = "WingList"
	visible = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	update()


## Looks at the wing now.
func update() -> void:
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var roster := _galaxy.wing_roster
	var rows := rows_for(roster, me)
	var title := "Your wing" if roster.leading else "%s's wing" % roster.leader[1]
	visible = not rows.is_empty()
	if rows == _rows and title == _title:
		return
	_rows = rows
	_title = title
	custom_minimum_size.y = PADDING * 2.0 + TITLE + ROW * rows.size()
	queue_redraw()


## [{mark, name, place, hull, order}] as [param me] can know it: hull 0 to 1, or -1 for nothing to show.
static func rows_for(roster: WingRoster, me: Character) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not roster.in_wing or me == null:
		return out
	if not roster.leading:
		out.append(_row("L", roster.leader[1], "Leader", roster.ship_of(roster.leader[0], me), me))
	for i in roster.members.size():
		var m: Array = roster.members[i]
		if m[0] == me.pilot_id:
			out.append({"mark": str(i + 1), "name": m[1], "place": "you", "hull": -1.0,
					"order": WingOrders.short(m, roster.leading)})
		else:
			out.append(_row(str(i + 1), m[1], WingOrders.short(m, roster.leading), roster.ship_of(m[0], me), me))
	return out


static func _row(mark: String, who: String, order: String, ship: Ship, me: Character) -> Dictionary:
	var row := {"mark": mark, "name": who, "place": "no contact", "hull": -1.0, "order": order}
	if ship == null:
		return row
	if ship == me.current_ship or ship.is_station or ship.is_capital:
		row.place = "aboard"  # The hull is the station's, not theirs.
		return row
	row.place = ContactBrackets.distance_text(ship.global_position.distance_to(me.current_ship.global_position))
	row.hull = clampf(float(ship.health) / maxi(ship.max_health, 1), 0.0, 1.0)
	return row


## [param text], cut short with dots if it is wider than [param width]: a target's name can be long.
static func fitted(text: String, font: Font, width: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL).x <= width:
		return text
	while text and font.get_string_size(text + "...", HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL).x > width:
		text = text.left(-1)
	return text + "..."


## A hull of [param share] in words: never "100%" when damaged, nor "0%" while it flies.
static func hull_text(share: float) -> String:
	return "100%" if share >= 1.0 else "%d%%" % clampi(roundi(share * 100.0), 1, 99)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
	var font := get_theme_default_font()
	draw_string(font, Vector2(PADDING, PADDING + 16.0), _title, HORIZONTAL_ALIGNMENT_LEFT, size.x - PADDING * 2.0,
			FONT_SIZE, TITLE_COLOR)
	var left := PADDING * 2.0 + BADGE
	var top := PADDING + TITLE
	for row in _rows:
		draw_rect(Rect2(PADDING, top + 2.0, BADGE, BADGE), DIM_COLOR, false, 2.0)
		draw_string(font, Vector2(PADDING, top + 18.0), row.mark, HORIZONTAL_ALIGNMENT_CENTER, BADGE, FONT_SIZE, TEXT_COLOR)
		var place := font.get_string_size(row.place, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL).x
		draw_string(font, Vector2(left, top + 17.0), row.name, HORIZONTAL_ALIGNMENT_LEFT,
				size.x - left - place - PADDING * 2.0, FONT_SIZE, TEXT_COLOR)
		draw_string(font, Vector2(size.x - PADDING - place, top + 17.0), row.place, HORIZONTAL_ALIGNMENT_LEFT, -1,
				SMALL, TEXT_COLOR)
		if row.hull >= 0.0:
			var bar := Rect2(Vector2(left, top + 25.0), BAR)
			draw_rect(bar, TEXT_COLOR, false, 1.0)
			draw_rect(Rect2(bar.position, Vector2(BAR.x * row.hull, BAR.y)), TEXT_COLOR)
			draw_string(font, Vector2(left + BAR.x + 6.0, top + 34.0), hull_text(row.hull), HORIZONTAL_ALIGNMENT_LEFT, -1,
					SMALL, TEXT_COLOR)
		var order_left := left + (BAR.x + 48.0 if row.hull >= 0.0 else 0.0)  # Past "100%".
		draw_string(font, Vector2(order_left, top + 34.0), fitted(row.order, font, size.x - order_left - PADDING),
				HORIZONTAL_ALIGNMENT_RIGHT, size.x - order_left - PADDING, SMALL, DIM_COLOR)
		top += ROW
