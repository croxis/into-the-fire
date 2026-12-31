# ai/

Loaded when working in `ai/`. Project-wide rules are in the top-level `CLAUDE.md`. Design and the slice plan:
the design doc's "NPC AI: first pass" section (owner's decisions are recorded there). How each class works
is in its doc comment; this file keeps how they fit together, the owner's decisions and the traps.

NPC AI runs on the server only, for NPC characters (`Character._update_brain_active`). Layers: a commander
decides and posts objectives (`objectives/`); crew claim them by utility and carry them out in LimboAI trees;
an AI pilot flies the helm.

## Commander

`roles/command.tres`, on the Command capability: whoever sits at a Command console as an NPC (Babylon 5's
`StationCommand`). Once a second: `AssessThreat`, `EvaluateFighterNeed` (doctrine), `PostPatrolObjective`,
`PostInterceptObjectives`, `PostHyperspacePatrol`, `PostReinforcements`, `SendCargoRuns` (every 10 s), then the raiding carriers' trees. The logic is in classes without nodes (`ThreatAssessment`,
`CommanderPatrol`, `CommanderIntercept`, `CommanderReinforce`); the tasks are thin.

- Only last known positions are used, never a contact's real one (fog of war). Keep one beside its body
  (`System.body_at`), never as a bare point: everything on rails leaves a point behind (issue 54).
- Which systems had hostiles is remembered apart from contacts (`ThreatMemory`), relative to the system's gate:
  a point in Sol's own space is left behind at once, as its gate and stations ride rails. Help goes only where
  its side is outnumbered (owner, 2026-12-22).
- Doctrine `intercept_range` (owner, 2026-11-29) is how far NPCs engage on their own, from their own ship: a
  posted intercept beyond it is left to players, one assigned outright is followed anyway. Child factions use
  their parent's doctrine (`Faction.get_doctrine`). Patrol sizes: `documentation/patrol_doctrine.md`.
- Only pilots who accepted the patrol count: a player flying nearby displaces nobody (owner 2026-11-29). A
  surplus gets DOCK orders home, NPCs first.
- In the arena B5 and its staff are in no wing, neutral to all of them, so its commander sees no threat
  there (owner, 2026-11-29): `ThreatAssessment` stays on faction hostility for this reason.
- Patrol routes: Marker3D waypoints under a ship scene's `PatrolRoutes`, relative to the ship without scale.

## Crew and pilots

`roles/crew.tres` runs in the brain's IdleState (no console: claim, then launch for it); `roles/pilot.tres` on the
Helm capability. Both think once a second. One claim per pilot, kept on the board by pilot ID, so it
survives the move from carrier to fighter. Launching is the player's own path (`ShipLaunch.launch`).

- `CrewOrders.can_do`: only the posting carrier's air group (`flies_for`), or the pilot an order was given to
  outright (`given_to`: the WaveDirector's Raiders).
- Take orders (`trees/take_orders.tres`): a pilot on PATROL breaks off for an INTERCEPT it can take, else keeps its
  claim, else an order given to it, else the best posted (none while it has a console order). While a claim is
  held it runs only every `think_ticks` (60).
- Fly orders (`trees/fly_orders.tres`): one dynamic branch per order type, so a branch ends the moment the claim
  changes. A PATROL's route is sent once: a fight doesn't restart it.
- DOCK: `HasDockClearance` only looks; `HoldOffForClearance` asks once a second. Asking renews a clearance, and one
  never left to lapse would hold the bay for good. The way in is three tasks: `FlyToBay`,
  `StopAtBay`, then `DockIn`, which renews the clearance once. After a break it starts over from `FlyToBay`.
  `DockOrder` gives the clearance back however the order ends.
- For a tick after docking the old character's tree still runs, on a ship queued for deletion: a task that
  changes an order must check that (a cargo run turned back there).
- The pilot tree: Wait 1 s, then a dynamic selector: clear of the station's bay (`ClearStationBay`, once a launch), fight, else travel, else hyperspace patrol, else reinforce,
  else claim and fly, else `ReturnToPost`, `KeepOffBeacons`, `HoldStation`. So orders wait while it fights.
- A capital's idle helmsman keeps it where it is, on its jets (`AiPilot.keep_station`; not `fly_to`: it turns right
  about to brake, and its bay with it): `KeepOffBeacons` in hyperspace, 18 km off beacons, `HoldStation` by a
  station or gate. To its post (`ShipPost`) only when ordered. `System.beams` is never null: ask `Zones.hyperspace()` where it is.

## Cargo runs

A station's pilot trades with one of its own shuttles (#63): `CargoRun` holds the rules, the CARGO_RUN
order all of its progress. `trees/work_cargo_run.tres` trades aboard (when it fails, they launch), `trees/cargo_run.tres` flies, by the gates too. `CommanderCargo` picks runs by
profit an hour; `CargoDesk` (a station's component) also does under a player, with their off switch. Owner's
decisions, slices, failures and traps: `documentation/npc_cargo_runs.md`.

`CompanyTrade`: a trading company's NPCs (Interplanetary Expeditions, owner 2026-12-25) on runs with `company_id`: its treasury
pays everywhere, any two stations, ending where the hold is empty. Its base's commander must never count or use its runs, ships or pilots.

A threatened one runs (`CargoAlarm`, #75; whether it does stays in code, as both trees ask it): `CargoRun.destination` is its shelter then, `next_station` where the run goes on.
In hyperspace only once hit (owner, 2026-12-25): running on sight, every raid came away with nothing.

## Escorts

Fighters beside a ship until it is home, through gates too (#67 to #69): `EscortDuty` holds the rules, `trees/escort.tres` flies. Commanders
send them with cargo shuttles while hostiles are remembered (`CommanderEscort`, #70), or a player asks by comms (`EscortRequest`, #71); host command `npc_escort`.
They fight only within 5 km of it. Nobody replaces one that drops out (owner, 2026-12-23). Steps and traps:
`documentation/npc_escorts.md`.

## Fighting

`Engagement` picks the target, `trees/fight.tres` says why a pilot isn't fighting, `GunFight` (`AiPilot.engage`) aims.

- Targets come only from its side's fog-of-war picture. Arena wings are one side, which knows all its own
  ships, so range, not sensors, decides there. Players see the same hostility rule: `ContactBrackets` red.
- The trigger rides in the pilot's input record (`Character._apply_input`), so NPC shots are the players' fire
  events and the server decides hits.
- It aims its guns, not its nose, and holds fire unless the first hull along them is the target's (`GunAim.line_clear`).
  Use `ShotField.first_hull_along` for such tests: world rays missed hulls in Ran, and a bounding sphere was too
  coarse near Babylon 5 and slowed the server to a third of real time.
- `GunFight.STANDOFF`, `FIRE_RANGE` and the 15 m miss distance are placeholders; tuning is the owner's.

## AI pilot

`AiPilot` (`Character.ai_pilot`, `InputSource.AI`) is an NPC's helm input: `fly_to`, `follow`, `halt`, `dock`,
`keep_station`, `hold_off`, `engage`, `escort`, `thread_vortex`, `follow_beam`. Steering only: what to do is the trees' (owner 2026-12-14).
Each manoeuvre is a class in `pilot/` with its own state (#86); `AiPilot` keeps the orders, which one it flies, plain
routes and `halt`. Reactions within a tick or two (a vortex closing) stay in code, not in trees.

- It steers every second tick, NPCs in turn (`input_at`, 2026-12-27); between, its helm keeps the input and the ship flies on. What
  counts time in a manoeuvre uses the ticks `steer` is given, not one a call. 1,600 flights and fights, old against new: no difference.
- `_read_input` skips NPCs, which carry the server's peer ID.
- Measure a ship's accelerations from its engines (`Steering.accelerations`): rated thruster forces don't add up, as many
  are angled.
- Spin and aim gains come from the ship's own turning acceleration (`Steering.turn_gains`), damped toward the line of
  sight's turn, not to zero. With fixed Starfury gains a Raider swung across its target and never fired. Never
  measure while frozen: the inertia reads as 1. Tests: `test_npc_aim.gd`.
- Stations and capitals are flown round (`HullAvoidance`, `System.hull_avoidance`); small ships are not avoided.
  Open vortices too (`VortexAvoidance`, `test_vortex_avoidance.gd`), unless threading one or on a beam; a Hyperion turns
  too slowly to be sure of it (issue 19).
  All the space a `RotatingSection` sweeps is in the way of a flight, not of a shot.
- Flight tests run 4 ticks per frame.

## Travel, hyperspace patrol, reinforcing

`npc_travel.gd`, `hyperspace_patrol.gd`, `commander_reinforce.gd`; detail in `documentation/npc_travel.md`. A jump
makes a new character: trees pick the leg by place, and only plain blackboard data survives.

Anywhere in hyperspace, for any job: `AiPilot.follow_beam`, never `fly_to` far. It goes
beacon to beacon (`HyperspaceNav`, owner 2026-12-31). `test_hyperspace_nav.gd`.

## Raids on the beam

The commander picks what to do in `trees/prowl.tres` (where the carrier waits and hides), then `trees/send_raids.tres`; the
rules are in `commander_prowl.gd` and `commander_raid.gd`. Prowl stays first: nobody may launch in the thought that hides or moves
the carrier. Pilots: `raid_duty.gd`, `tasks/raid/`. Detail: `documentation/raids.md`. When the fight tree has a target the
order's tree doesn't tick, so `RaidDuty.target_for` must give none once a raid is over.

## Trees

A console's trees run every 3 ticks, NPCs in turn (`characters/operating_console_state.gd`). So no task may count
its own runs, or look for a state that lasts a tick or two.

A task extends `CharacterAction`, `CharacterCondition` or `CharacterDecorator` (`ai/character_*.gd`), which give it
`get_character()`, `get_ship()`, `get_galaxy()` and `look_due(ticks)` for looking only every so often. Three copies, as
GDScript has no mixins: keep them alike. They stay out of `tasks/`, where LimboAI offers every script as a task.

A console's BTPlayer sits inside the brain HSM, hence the walk up to the character (`Character.find_for`). Trees are
hand-edited `.tres` (keep the uid); the editor can save its cached copy of a tree over the file when it saves a scene
using it: rescan after editing one.
