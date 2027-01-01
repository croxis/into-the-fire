# Wings that players lead

`documentation/wing_leaders.md` has the design, the owner's decisions and what is built. `LedWings` (`Galaxy.led_wings`) holds
the rules and is the only thing that changes a `LedWing` record (`WorldState.led_wings`). `WingRules` is scenario data.

- Not an air group's wing (`AirGroups`), which is where a pilot belongs. A led wing lasts one summons.
- Its NPC pilots are those who claim its `LED_WING` objective; `LedWing.members` also lists the players. `EscortDuty` flies the
  order as an escort of the leader's ship, but never ends it: `LedWings` does.
- Take a pilot out with `EscortDuty.drop`, never by releasing the claim alone: they would stay out there with no orders.
- Every request comes in by a `request_*` RPC and finds its sender from the connection. Rank, place, money and wing are checked
  on the server, whatever the client's menu shows.
- Never tell anyone outside a wing that it exists, and compare true factions (`Character.faction`): a leader may be a Raider under
  cover. The order has `npcs_only`, so it is never sent to players as a posting.
- Wages are taken ahead, a pilot's first as they launch (never at the summons, or summoning over and over would empty a
  treasury). Who had theirs (the order's `paid`) and the time left are saved, so a restart can't take them twice.
- Choose who may go before keeping the patrol's places (`CommanderReinforce.spare_pilots`, `may_go`), or the patrol loses pilots.
- Clients know a wing only by `WingRoster` (names and orders, to its leader and members alone). Never add where a wingman is or
  their hull: the HUD takes those from the ships that client sees, or fog of war leaks.
- `WingOrders` (`ui/hud/`) has the orders for the menu and the wheel. A new one: an `Order`, its number there, a `SHORT` name.
- An order is a `WingOrder` (IDs, saved in `led_wing_orders`). What it means in flight is `WingDuty` (`ai/`), flown by
  `ai/trees/led_wing.tres`. `Order` is sent by number and saved by name: add at the end, never rename.
- A target's ID is a client's word: look it up with `_target_of`, and answer the same for hidden, elsewhere and made up. Judge
  hostility by what the leader takes it for, never by its true faction, or a refusal gives away a Raider under cover.
- Missions (`WingMissions`, `LedWings.missions`): a `WING_MISSION` is claimed by players only, its NPCs hold the wing's `LED_WING`. End
  a wing only by `LedWings.end`, which calls its mission off too, and take a player out through `missions.left`, or they keep the claim.
- A mission's players are paid behind, NPCs ahead. Merit and pay go by when each joined (`params.since`).
- An NPC who leads one holds the `LED_WING` order too, never a claim on the mission: know them by `params.leader` and
  `LedWing.leader_pilot_id`. It takes one by `take_as_npc`, not `take`, and orders by `WingLeader` (`ai/`) through `give_order`, only
  when something changes, as each order is a HUD line for the players in it.
- A cargo ship gets a wing or ordinary escorts, never both (`sends_wing`; owner, 2027-01-01). Ask `EscortDuty.beside` who is with it,
  not `order_for`, which knows only ordinary escorts.
- "Cover me" is kept without a target. From an NPC leading an escort the same order means the cargo ship (`charge_for`).
- To come: hunt, intercept and raid (9).
