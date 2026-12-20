# ai/

Loaded when working in `ai/`. Project-wide rules are in the top-level `CLAUDE.md`. Design and the slice plan:
the design doc's "NPC AI: first pass" section (owner's decisions are recorded there).

NPC AI runs on the server only, for NPC characters (`Character._update_brain_active`). Layers: a commander
decides and posts objectives (`objectives/`); crew claim them by utility and carry them out in LimboAI trees;
an AI pilot flies the helm. LimboAI is an engine module here.

- **Commander** (`roles/command.tres`, on the Command capability, `ship_systems/workstations/command.tscn`):
  whoever sits at a Command console as an NPC (Babylon 5's `StationCommand`). Once a second: `AssessThreat`
  (`ThreatAssessment.observe` then `threat_to`: contacts hostile to the commander's faction that the side's
  ships detect, remembered 60 s on that faction, decaying; hostility from `factions/hostility.gd`: faction
  relations, plus the arena rule), `EvaluateFighterNeed`
  (doctrine), `PostPatrolObjective`, `PostInterceptObjectives` (`CommanderIntercept`: one INTERCEPT per
  remembered contact in its system within `patrol_radius`, `fighters_per_contact` slots, at the last known
  position, never the real one; follows moves over 250 m; forgotten: claimants rejoin the patrol if it has
  room, else are recalled; posting cancelled), `PostHyperspacePatrol` (doctrine `hyperspace_patrol`, below). Doctrine `intercept_range` (owner, 2026-11-29) is how far
  NPCs engage on their own, from their own ship: a posted intercept beyond it is left to players, one
  assigned outright is followed anyway. Child factions use their parent's doctrine (`Faction.get_doctrine`).
  In the arena B5 and its staff are in no wing, neutral to all of them, so its commander sees no threat
  there (owner, 2026-11-29; `ThreatAssessment` stays on faction hostility for this reason).
  The logic is in `CommanderPatrol` (no nodes; the tasks are thin), tested in `test_commander_patrol.gd`.
- **Counting and recall**: only pilots who accepted the patrol count (a player flying nearby displaces
  nobody, owner 2026-11-29). When fewer are wanted than have accepted, the commander releases the surplus's
  claims and assigns each a DOCK order home (NPCs first; pilots no longer in the world just lose the
  claim), then shrinks the posting; none wanted cancels it. AI small craft dock at `Ship.small_craft_bays`.
- **Patrol routes** (`patrol_route.gd`): Marker3D waypoints under a ship scene's `PatrolRoutes`, relative to
  the ship without scale. Babylon 5 has Inner (10-12 km), the Hyperion Escort (4 km).
- **AI pilot** (`ai_pilot.gd`, `Character.ai_pilot`): an NPC's helm input on the server
  (`InputSource.AI`; `_read_input` skips NPCs, which carry the server's peer ID). `fly_to` a point and hold,
  `follow` a route (relative to an anchor ship, looping or holding at the end), `stop`. Newtonian: it wants the
  velocity it can still brake from on reverse thrust (80%), closing in at 0.25/s of the distance near a hold
  point, points the nose at the velocity change and thrusts each axis toward it. Accelerations are measured
  from the ship's engines (rated thruster forces don't add up: many are angled); a Starfury: 37.5 m/s²
  forward, 14.2 reverse, 4.2 sideways. `engage(ship)`: holds `STANDOFF` (800 m) matching the target's
  velocity, nose on `lead_point` (bolts carry the shooter's velocity), `wants_fire` within `FIRE_RANGE`
  (2 km) when a bolt would pass within 15 m (placeholders; tuning is the owner's); both from a station's or capital's hull (`reach_of`). Spin is damped toward
  the line of sight's own turn (`_turn`'s `aim_spin`): damped to zero, it trailed a crossing target by
  2.5 degrees and never fired. An integral of the aim error (`AIM_INTEGRAL_GAIN`, capped) cancels a
  steady push (side thrusters turn a Starfury slightly: its engines sit 1.3 m aft). Near an anchor it adds the anchor's velocity (keeps station
  with a carrier under way), and within 300 m of a hold point settles gently. `dock(carrier, from, lane)`: to the
  cleared bay's approach marker on the pilot's side, leaving it only once slow, then in at 15 m/s;
  `hold_off` waits at one while queued (deck control, `ships/CLAUDE.md`). Flight tests run 4 ticks per frame and excuse the known
  Jolt job pool warning (`Ticks.excuse_jolt_job_pool`).
- **Round big hulls** (`hull_avoidance.gd`, `System.hull_avoidance`): twice a second a pilot flying a route (line
  plus 50 m of room) or a fight (line only) asks whether a station or capital is in the way, and heads for the
  corner of the box round it that makes the shortest clear way (`AiPilot._detour`, `_steer_round`). Not on the last
  leg into a bay, nor when that hull is where it is going. About 0.07 ms a search; small ships are not avoided.
- **Turning** (`AiPilot.turn_gains`): spin damping and the aim integral are set from the ship's own turning
  acceleration, measured once (never while frozen: its inertia reads as 1). With fixed Starfury gains a Raider
  swung across its target and never fired. Tests: `test_npc_aim.gd`.
- **Crew and pilots** (`CrewOrders`, thin tasks in `tasks/crew/`): `roles/crew.tres` runs in the brain's
  IdleState (an NPC with no console: claim, then launch for it); `roles/pilot.tres` on the Helm capability
  (claim, then fly it). Both think once a second (wait first). One claim per pilot, kept on the board by
  pilot ID, so it survives the move from carrier to fighter. Choice: `UtilityScorer` multiplies
  `UtilityConsideration`s (an input 0..1 through a `Curve`, with a weight); `CrewOrders.can_do` lets only
  the posting carrier's air group (`flies_for`), or the
  pilot an order was given to outright (`given_to`: the WaveDirector's Raiders), PATROL or INTERCEPT (they `fly_to` its position and hold, re-aimed when it moves; no firing).
  The take-orders tree (`trees/take_orders.tres`; tasks in `tasks/crew/`) picks: a pilot on PATROL breaks off for an INTERCEPT it can take, else a held claim is kept, else an order given to it, else the best posted (none while it has a console order); `ClaimObjective` runs it, and while a claim is held only every `think_ticks` (60; the crew tree, which waits a second anyway, 0). A pilot at the helm then flies what it holds with the fly-orders tree (`trees/fly_orders.tres`): one dynamic branch per order type, so a branch ends the moment the claim changes. INTERCEPT: `fly_to` the last known position, re-aimed when it moves. PATROL: `follow` the route round the anchor, sent once (a fight doesn't restart it). DOCK (`DockOrder` gives the clearance or queue place back however it ends): cleared (`HasDockClearance`, which only looks) then `DockIn`, else `HoldOffForClearance`, which asks deck control once a second, since asking renews a clearance and one that is never left to lapse would hold the bay for good. Launch is `ShipLaunch.launch(carrier, character)`, the player path's own.
- **Fighting** (`engagement.gd`, `trees/fight.tres`): the pilot tree is Wait 1 s, then a
  dynamic selector: the fight tree (behind a 0.5 s Cooldown; conditions IsFighter, HasDoctrine, not IsRetreating, not IsGoingHome, then EngageNearestHostile, else StandDown, which fails so orders go on), else Travel, else Hyperspace patrol, else Claim + Fly. `Engagement.pick_target`: the nearest ship hostile to the pilot (`Hostility.hostile_to`: their faction, or in an arena another wing of their air group)
  in its player's fog-of-war picture (`FogOfWar.view_of`), within doctrine `intercept_range` of its own ship,
  keeping its current target while that qualifies; none while the hull is under `retreat_when_hull_percent`
  or with a DOCK order; fighters only. Arena wings are one side, which knows all its own ships, so range,
  not sensors, decides there. Orders wait while it fights. Its trigger rides in its input record
  (`Character._apply_input`), so NPC shots are the players' fire events and the server decides hits. It
  Players see the same rule: `ContactBrackets` draws hostile ships red. It turns its guns (not nose) on the lead point and holds fire unless the first hull along them is the
  target's (`AiPilot.line_clear`: each hull near the line tested in its own frame,
  `ShotField.first_hull_along`, since world rays missed hulls in Ran; a bounding-sphere check alone was too
  coarse near Babylon 5 and slowed the server to a third of real time).
- **Travel and hyperspace patrol** (`npc_travel.gd`, `hyperspace_patrol.gd`, `trees/`, `tasks/travel/`,
  `tasks/hyperspace_patrol/`; `documentation/npc_travel.md` has the detail): a TRAVEL order or a claimed
  HYPERSPACE_PATROL each runs a `DynamicSequence[condition, BTSubtree]` after the fight tree (dynamic, so a fight
  still interrupts). Their trees pick the leg from where the ship is each tick: a jump makes a new character
  (`ZoneTransfer`), so only plain blackboard data survives. AI pilot primitives: `thread_vortex` (tests
  `test_npc_vortex_entry.gd`), `follow_beam` (braking planned on the main engines, `beam_brake`; tests
  `test_npc_crossing.gd`), `halt`.
- **BT agents**: a console's BTPlayer sits inside the brain HSM, so tasks find their character with
  `CommanderPatrol.character_of(agent)`. Trees are hand-edited `.tres` (keep the uid); the editor can save its
  cached copy of a tree over the file when it saves a scene using it: rescan after editing one.
