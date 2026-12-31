class_name WingOrders
extends RefCounted
## What a player can do about a wing just now, for the wing menu (WingMenu) and the controllers'
## wheel (RadialMenu), so both have the same things in the same places (#114). A place in the list is the
## number key, and on the wheel the direction, clockwise from the top.
##
## `who` is the pilot ID an order is for, or 0 for the whole wing.

## In the order of documentation/wing_leaders.md. `order`: LedWings.Order.
const ORDERS: Array[Dictionary] = [
	{"text": "Form up on me", "order": LedWings.Order.FORM_UP},
	{"text": "Attack my target", "order": LedWings.Order.ATTACK},
	{"text": "Engage at will", "order": LedWings.Order.ENGAGE_AT_WILL},
	{"text": "Cover my target", "order": LedWings.Order.COVER},
	{"text": "Hold here", "order": LedWings.Order.HOLD_HERE},
	{"text": "Return to base", "order": LedWings.Order.RETURN_TO_BASE},
]
## An order somebody has, in the list on the HUD.
const SHORT := {LedWings.Order.FORM_UP: "Form up", LedWings.Order.RETURN_TO_BASE: "Return to base",
		LedWings.Order.ATTACK: "Attack", LedWings.Order.ENGAGE_AT_WILL: "Engage at will",
		LedWings.Order.COVER: "Cover", LedWings.Order.HOLD_HERE: "Hold"}

## What the menu is about. One that is open closes when it changes: its places mean something else then.
enum Kind { NO_WING, MEMBER, LEADER }


static func kind_of(roster: WingRoster) -> Kind:
	if not roster.in_wing:
		return Kind.NO_WING
	return Kind.LEADER if roster.leading else Kind.MEMBER


## [{text, action, order, target}], action "" for what can't be done. [param target]: what [param me], the
## local player, has selected. Attacking takes something hostile, and "Cover my target" is "Cover me" with
## nothing selected they could cover: in a fight, that is mostly an enemy.
static func options_for(roster: WingRoster, who := 0, me: Character = null, target: SpaceObject = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match kind_of(roster):
		Kind.NO_WING:
			var text := "Your side lends no wings"
			if roster.pilots:
				text = "Summon a wing (up to %d)" % roster.pilots
			elif roster.needs:
				text = "Summon a wing: needs %s" % roster.needs
			out.append({"text": text, "action": "wing_summon" if roster.pilots else ""})
		Kind.MEMBER:
			out.append({"text": "Leave the wing", "action": "wing_leave"})
		Kind.LEADER:
			for o in ORDERS:
				var about := target_for(o.order, me, target)
				var can: bool = not is_gone(roster, who) and (about != 0 or o.order != LedWings.Order.ATTACK)
				out.append({"text": "Cover me" if o.order == LedWings.Order.COVER and about == 0 else o.text,
						"action": "wing_order" if can else "", "order": o.order, "target": about})
	return out


## The ship ID [param order] is about when [param me] has [param target] selected, or 0. Hostility as on
## their HUD (ContactBrackets).
static func target_for(order: int, me: Character, target: SpaceObject) -> int:
	var system := System.find_for(target) if target is Ship else null
	if me == null or system == null or target == me.current_ship:
		return 0
	var hostile := Hostility.hostile_to(me, target, system.arena)
	return target.ship_id if (order == LedWings.Order.ATTACK and hostile) \
			or (order == LedWings.Order.COVER and not hostile) else 0


## [param member]'s order (WingRoster.members) in the list, for its leader or ([param leading] false) anyone
## else in the wing.
static func short(member: Array, leading: bool) -> String:
	var text: String = SHORT.get(member[2], "")
	if member[3]:
		return "%s %s" % [text, member[3]]
	return text + (" you" if leading else " leader") if member[2] == LedWings.Order.COVER else text


## Whether [param who] was picked and has left the wing since. The orders are off then: one meant for
## them must not go to everybody.
static func is_gone(roster: WingRoster, who: int) -> bool:
	return who != 0 and roster.place_of(who) < 0


## Whom an order is for after [param who]: the whole wing, then each in turn, and round again.
static func next_who(roster: WingRoster, who: int) -> int:
	var next := roster.place_of(who) + 1 if who else 0
	if not roster.leading or is_gone(roster, who) or next >= roster.members.size():
		return 0
	return roster.members[next][0]


static func title_of(roster: WingRoster, who: int) -> String:
	match kind_of(roster):
		Kind.NO_WING:
			return "Wing"
		Kind.MEMBER:
			return "%s's wing" % roster.leader[1]
	if is_gone(roster, who):
		return "No longer in your wing"
	var place := roster.place_of(who)
	return "Wing: %d %s" % [place + 1, roster.members[place][1]] if place >= 0 \
			else "Wing: everyone (%d)" % roster.members.size()


## Asks the server for [param option] (one of options_for). It checks all of it again, and answers on the HUD.
static func send(galaxy: Galaxy, option: Dictionary, who: int) -> void:
	match option.action:
		"wing_summon":
			galaxy.led_wings.request_summon.rpc_id(1)
		"wing_leave":
			galaxy.led_wings.request_leave.rpc_id(1)
		"wing_order":
			galaxy.led_wings.request_order.rpc_id(1, option.order, who, option.target)
