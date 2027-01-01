# objectives/

Loaded when working in `objectives/`. Project-wide rules are in the top-level `CLAUDE.md`. Design: the design
doc's "NPC AI: first pass" section.

How orders pass down a chain of command, to NPCs and players. `Objective` is one order, plain data
(`to_data`/`from_data`); `ObjectiveBoard` (`WorldState.objectives`, `Galaxy.state.objectives`) holds a
world's and is the only thing that changes them on the server.

- **Players** (`WorldReplicator`): once a second each player's client is sent what concerns it
  (`relevant_for`: open postings for its side, its claims and assignments) when new or changed, and told to
  forget the rest. A client's own board is that mirror (`apply`/`forget`), read by the HUD's
  `ObjectivesPanel` (Accept, Drop). Accept and Drop are RPCs; the pilot and side come from the connection,
  the board checks the claim; one claim per player, as for NPCs. A filled posting isn't sent to anyone
  who didn't claim it.
- **The players' patrol** (owner, 2026-12-27): a second PATROL beside each commander's own,
  `params.players_only`, that NPCs never take and that never fills (`CommanderPatrol.keep_player_patrol_posted`).
  `claim` refuses it unless `by_player`, which only `WorldReplicator.claim_for_peer` passes. Code that looks for
  "the" patrol, or counts its open slots, must skip it (`Objective.is_for_players`).
- **Players first** (#90): NPCs leave a new or reopened PATROL or HYPERSPACE_PATROL slot alone for 30 s while some player
  could take it (`CrewOrders.claim_posted`). Other types are urgent and don't wait.
- **Players patrol from home** (owner, 2026-12-27): of either kind of PATROL posting, a player is offered and may
  claim only those round their `wing_carrier_id` (none if 0: trading companies, undercover starts). Other types and
  NPCs are not held to it. Pass `by_player` to `open_for` too: a host's HUD reads the server's whole board.

- **Posted or assigned.** A posting has `slots` any character on its faction's side, or a faction below it,
  may claim; never a side above the issuer's. A carrier's patrols and intercepts are also its own air
  group's, whatever their faction, unless hostile (`_in_scope`, `carrier_id` = `Character.wing_carrier_id`:
  a Jovian station's Earthforce pilots, owner 2026-12-22). It is FILLED once every slot is claimed and opens
  again when a claim is released. An assignment is for one pilot (`assignee_id`). Same record either way, so
  an issuer's choice between them can change without changing the data.
- **IDs only.** Pilots by pilot ID, factions by faction ID, issuer 0 for the world itself. Objective IDs come
  from `WorldIds.next_objective` (`WorldState` hands a replaced counter to the board).
- **Over means gone.** Completed, cancelled and expired objectives leave the board at once (`_close`), so a long
  game doesn't pile them up: `get_objective` gives null. Hold the `Objective` itself to see how it ended.
- **Rewards** (economy slice 6, #34; owner 2026-12-22): `post_rewarded` moves the reward from the payer's
  account into an escrow account of the objective's own (null, nothing posted, if they can't cover it).
  Completed: shared by its claimants (an assignment: its assignee), wallets found by `WorldState.find_pilot`.
  Unearned, cancelled or expired: back to the payer. `to_outsiders`: mercenary work, any side not hostile.
- **Goods contracts** (`post_delivery`, type TRADE with `units`): `reward` is per unit, paid by `deliver` as
  `Market.trade` moves the cargo, on top of the market's price. Nobody claims one: whoever it is open to
  delivers, several at once. Expiry runs on the economy tick (`EconomyTick`), once a minute.
- **Patrol pay** (economy slice 7b, #35; owner 2026-12-22: no salaries): `PatrolShifts` (`Galaxy.patrol_shifts`),
  5-minute shifts for a PATROL claimant out in a small craft; waypoint hits paid by the anchor's operating fund
  (an NPC's sunk, its wage); rules in its doc comment. A player's patrol is over after one shift, and they must
  dock before they take another (owner, 2026-12-27; `must_dock`). The client gets its shift in `Purse.patrol`; the next
  waypoint is drawn by `ContactBrackets`. Not saved. Test: `test_patrol_shifts.gd`.
- **Merit** (#111, owner 2026-12-30): patrols earn players merit, which brings and takes ranks (`Galaxy.merit`;
  `documentation/wing_leaders.md`). Bases of a faction with `MeritRules.hyperspace_patrol_rank` (the Sandbox's Earthforce
  and Babylon 5: Petty Officer) also hold a players' HYPERSPACE_PATROL for that rank and up (`HyperspacePatrol.keep_player_patrol_posted`): one
  circuit, no time limit. A posting's `min_rank` is checked for players only, by name (`Objective.rank_allows`);
  `npcs_only` hides the commander's own from them. The patrol's must-dock rule covers both. Test:
  `test_promotion.gd`.
- **Checked claims.** `claim` returns why a claim is refused ("" when made). When players can claim they will
  send an objective ID; check it here, never trust it.
- **Types.** `Objective.Type` lists general and specific kinds; an NPC only takes the types it has behaviour
  for. First pass: PATROL: `params.route` (Array of Vector3 relative to the ship `params.anchor_ship_id`, so a
  moving carrier's patrol moves with it; `PatrolRoute.from_anchor`) and `params.system`. Default routes are
  `PatrolRoute` nodes (Marker3D waypoints) under a ship scene's `PatrolRoutes`; `PatrolRoute.pick` takes one
  that fits a radius, else builds a ring. DOCK (an order home: `params.carrier_id`, `params.system`): the
  pilot flies into the carrier's bay (`AiPilot.dock`); docking there completes it (`CrewOrders.docked`).
  INTERCEPT (`ai/commander_intercept.gd`): `params.position` (last known, from `params.body`; moved with `set_params`),
  `contact_ship_id`, `anchor_ship_id`, `system`. MAN_CONSOLE (assigned, standing: `ship_id`, `console`
  path; `ai/crew_consoles.gd`). TRAVEL (assigned: `destination` system name, optional `via_gate_id`;
  `ai/npc_travel.gd`). REINFORCE (posting: `system` to help,
  `home`, `anchor_ship_id`; `ai/commander_reinforce.gd`). CARGO_RUN (assigned: `from_id`, `to_id`, `good`, `units`,
  its `step` and results; NPCs only; `ai/cargo_run.gd`). ESCORT (posting its
  picked pilots claim at once: `charge_id`, `anchor_ship_id`, `system`, `places`; `ai/escort_duty.gd`). HOLD_STATION (assigned, standing, to a carrier's helm: `position`, `anchor_ship_id`;
  `ai/commander_prowl.gd`). RETURN_TO_POST (assigned to a helm: `anchor_ship_id`; `ships/ship_post.gd`; nothing gives
  it yet). WING_MISSION (posting, claimed by players only, though an NPC may lead it: `kind`, `anchor_ship_id`, `leader`, its times;
  `led_wings/wing_missions.gd`, which alone claims and releases it). New types go at the end of the enum (sent as numbers). An
  order assigned to a character comes before any posting (the take-orders tree, `ai/trees/take_orders.tres`). A character holds no copy
  of its objectives: ask `claimed_by(pilot_id)` / `assigned_to(pilot_id)`.
- Replaces the old `orders/` resources (removed 2026-11-27); its typed array of itself kept a script alive
  at exit.
