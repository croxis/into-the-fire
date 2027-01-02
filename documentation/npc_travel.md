# NPC travel through hyperspace

How NPC pilots go from one star system to another, and patrol hyperspace. The code is in `ai/`
(`ai/CLAUDE.md` has the rest of the NPC AI). The owner approved a 7-slice plan on 2026-12-14:

1. the TRAVEL order and leaving by the gate;
2. going into the vortex;
3. crossing hyperspace;
4. the whole trip;
5. hyperspace patrol;
6. reinforcing another system;
7. escort and ferry: `npc_escorts.md`.

Everything here runs on the server.

## Travel

Files: `ai/npc_travel.gd` (`NpcTravel`), `ai/trees/travel.tres`, `ai/trees/leave_by_gate.tres` (the origin
leg), `ai/tasks/travel/`.

- **The order.** A TRAVEL order is assigned to one pilot. A host can give one with
  `npc_travel <ship> <system>` on its console. Patrols also give one, to send a pilot home.
- **Without the order.** REINFORCE and CARGO_RUN run travel.tres as a subtree of their own trees, with their system as
  the destination (`cargo_run_elsewhere.gd`).
- **Asking first.** `NpcTravel.can_reach` says whether the gates allow the trip, `seconds_between` about how long it takes.
- **Where it sits in the pilot tree.** The order runs `DynamicSequence[HasTravelOrder, BTSubtree travel.tres]`,
  after the fight tree (`ai/trees/fight.tres`), so a traveller still defends itself.
  - The act node is dynamic. A plain selector would resume a RUNNING travel leg without first looking for a
    fight.
- **Picking the leg.** travel.tres picks the leg from where the ship is, and checks again each tick.
  - A jump makes a new character (`ZoneTransfer`). So nothing may be remembered except plain blackboard data,
    such as a gate's `ship_id`.
- **Destination.** The order is complete.
- **Hyperspace** (slice 3), in order:
  - `FollowBeam`;
  - `HoldNearBeacon`, 3 km from the beacon, beside the beam, in the calm zone (`NpcTravel.exit_hold`);
  - `AwaitExitVortex`, which asks `BeaconRoute.ask_for_exit` and waits while the gate recharges;
  - `EnterVortex` with `exit`, into the yellow entry at the beacon. The gate that made it is in the other
    system.
- **Origin** (slices 1 and 2), in order:
  - fly to 2 km out on the `VortexMouth`'s +Z. The point is anchored to the gate, which may ride rails. Ships that
    wait together take places 200 m round it, big ones further out by their size (`NpcTravel.free_spot`), and
    each goes in straight ahead of its own place. A ship skips a place whose straight way passes another's place
    or crosses its way (`_way_clear`); nothing steers round another once under way, so big ships setting off
    side-on, nose to tail, can still bump.
  - wait there nose to the mouth (`AiPilot.face`), and ask only then: a cargo shuttle needs 10 s to turn and 21 s to
    go in, and an unused vortex is open for 30 s.
  - ask the gate to open: `RequestJump` in a RepeatUntilSuccess with a 2 s Cooldown, so a recharging gate is
    asked again;
    A gate open for a ship arriving counts as busy: its vortex here is a blue exit that takes nobody in, and a ship that
    flew into it held the gate open for good, with everyone after it stuck too (found in a long Sandbox run, 2026-12-25).
  - wait for the vortex to be fully open (`NetworkTime.tick`);
  - `EnterVortex` (`AiPilot.thread_vortex`), until the entry ride starts. It fails if the vortex closes or the
    order changes.
- **Riding in.** `RideIn` is the first leg: hands off while the vortex has the ship.
- **Measured** (slice 4, headless, 2026-12-15): a Starfury starting 8.5 km from Ran's gate reached Sol in 395 s
  of simulated time. That was 91 s in Ran and 303 s across about 305 km of hyperspace, before beam braking moved
  to the main engines (below).
  - The hyperspace leg takes longer than the 3.5 minutes the speed limit allows. The pilot speeds up from the
    exit, cruises at 0.9 of the limit, and brakes early.

## Threading a vortex

Code: `AiPilot.thread_vortex`, `VortexEntry` (`wanted_velocity`). Everything is worked in the vortex's frame and relative to it,
because gates ride rails.

- **Behind the mouth:** out beyond the rim, then forward.
- **In front:** in by the nearest way through the mouth (`nearest_lane`; for one that waited, straight ahead of its
  place), not by the axis. It goes in as soon as, sliding on as it does, it would cross within 70% of the safe window
  (`is_lined_up`); its side jets take the slide off on the way, its nose on the mouth. Until then it comes no nearer than 1.5 km.
  - An escort going in beside its charge keeps to its lane: within 300 m of it, drifting less than 15 m/s.
  - Until 2026-12-27 that was the rule for all, off the axis. A cargo shuttle still sliding as the exit opened swung to and
    fro across the axis for 98 s and held the exit open for 130 (#93).
  - From 1.5 km in, at 200 m/s.
  - Further out, as fast as it can still slow to 200 m/s by 1.5 km. A hyperspace exit opens when the ship is
    10 km off, already lined up.
- **Safety:** it doesn't go in if `VortexApproach.predict` sees a wall, or a crossing outside the safe window.
  Then it brakes back.
- **Waiting:** it waits while the vortex is not fully open. If the vortex goes, it holds at its stage point,
  moving with the gate.
- Tests: `test_npc_vortex_entry.gd`.
- **Raids charge** (`AiPilot.charge_vortex`, `VortexCharge`; owner, 2026-12-31), nobody else: `raids.md`.

- **Not too late:** a gate closes its vortex after 30 s with nobody in it (10 s after the last ship, when no other could
  still make it: `JumpGateControl.is_anyone_coming`), and that destroys a ship partway in. The
  pilot goes in only if it will be through the mouth 3 s before (`VortexEntry._in_time`, `JumpGateControl.closes_in`).
- **Traps**, met when cargo shuttles began to share gates (2026-12-23):
  - Two ships that waited at one point jammed together and missed one opening after another.
  - A gate that opens for a ship leaving its system puts the blue exit over the beacon, across the beam. Ships that waited on the
    beam were inside it, and were lost as it closed.

## Finding the way (#109)

Code: `ai/hyperspace_nav.gd` (`HyperspaceNav`), flown by `BeamFlight`. Owner, 2026-12-31: one general way of navigating
hyperspace, for every NPC.

Whatever an NPC is in hyperspace for (a trip, a cargo run, reinforcing, a patrol, a raid), its task names the goal with
`AiPilot.follow_beam`, a beacon or a place on a beam. The pilot works out the rest.

- **The route** (`way`): the shortest along the beams, by the same search as a player's course (`BeamRoutes`). It is worked out from
  where the ship is when it sets off, and again if a beam on it goes. So a fight or a jump on the way needs no memory of it.
- **Turning at a beacon.** At 1,350 m/s a cargo shuttle would need more than 100 km to turn. It slows on the way in to what
  its engines can turn within 20 km of the beacon (`corner_speed`), inside the 30 km halo, where it always has a signal. Then it
  gets back on the new beam before it speeds up again: sooner, it was 20 s without a signal past Sol. Straight on it hardly slows.
- **Past the beacon** it keeps 4 km off, on the side clear of the vortices that may stand there (`pass_point`), and turns away
  from any it drifts toward.
- **Its gate stays shut** for a ship that only passes, and for escorts beside it (`passes_by`).
- **Planning.** `NpcTravel.can_reach` wants beams all the way; `seconds_between` counts them, and a minute for each beacon passed.
- **Raider carriers** take the same route beside the beams, at 10% of the signal (`way_beside`, `BeamSlide`; `raids.md`).
- **Measured** (110 km, a turn, 110 km; from beside the first beacon to the far system): a Starfury 217 s, a cargo shuttle 337 s for
  70 degrees, 246 for 8, 375 for 150. An escort stayed within 500 m of its shuttle.
- Tests: `test_hyperspace_nav.gd`.

## Following a beam

Code: `AiPilot.follow_beam(goal, short)`, `BeamFlight` (`wanted_velocity`).

- **Speed and braking.** It flies straight for the point at 0.9 of the speed limit and brakes in time to stop
  `short` of it.
  - Braking is planned with `brake_for`: half of the main engines' acceleration, turned tail-first, or 80% of
    reverse thrust if that is more (owner, 2026-12-16, #22).
  - On reverse thrust a Starfury began braking from 1,350 m/s 85 km out. Now it begins about 49 km out.
- **Staying on the beam.** It is pushed sideways toward the beam at 200 m/s * (1 - signal strength), also with no
  signal: it knows the line of its route from the beacons' places (`TachyonBeams.nearest_point_toward`). Until
  2026-12-28 it steered by its ship's signal alone, and one bound for any but the nearest beacon, which its gate's exit
  doesn't point at, flew 4 to 17 km off the beam all the way. Now that is death (`LostInHyperspace`). Going
  to a place on no beam, it still reads only its ship's signal. Currents are undone by that push alone; there is
  no forecast.
- **Stopping early.** If the order goes before it arrives, `halt()` turns it to brake on its main engines and it
  holds there. There is no autobreak in hyperspace out of the beacons' halos.
- Tests: `test_npc_crossing.gd`, two systems 110 km apart, with currents on.

## Hyperspace patrol (slice 5)

Code: `ai/hyperspace_patrol.gd` (`HyperspacePatrol`), `ai/trees/hyperspace_patrol.tres`,
`ai/tasks/hyperspace_patrol/`. Owner, 2026-12-14 and 2026-12-16.

- **Posting.** A commander's `PostHyperspacePatrol` keeps one HYPERSPACE_PATROL posting round its ship.
  - It has doctrine's `hyperspace_patrol` slots: 0 by default, 2 for Babylon 5 in Sandbox and Testbox; none for a base far from a gate (`patrol_doctrine.md`).
  - Nothing is posted where the system's beacon has no beam.
  - With 0 wanted, the patrol is stood down and its pilots are sent home. A pilot that claimed it but has not
    launched only lets go, so no orders are left waiting for its next launch.
  - With fewer wanted, the posting never shrinks below those who took it. The surplus finish their circuit, and
    their slots are not filled again.
  - A pilot whose circuit is gone, because its beacon or beams went, is sent home.
  - It is a type of its own, not a PATROL: `CommanderPatrol.posting_of` finds the in-system patrol by type and
    anchor.
- **Taking it.** The carrier's air group claims and launches for it as for a patrol (`CrewOrders`).
- **In the pilot tree.** At the helm it runs `DynamicSequence[HasHyperspacePatrol, BTSubtree
  hyperspace_patrol.tres]`, after Travel and before the other orders.
  - The patrol tree rides in, flies the circuit in hyperspace, and anywhere else leaves by the gate.
  - The gate leg is travel.tres's own: both use `ai/trees/leave_by_gate.tres` as a subtree (issue 26).
- **The circuit** (`HyperspacePatrol.circuit`), for each beam from the home beacon:
  - out to the turn, 20 km along the beam;
  - out to 50 km along it (on a short beam, 5 km outside the far beacon's 10 km);
  - back to the turn.
- **Why it turns 20 km out.** A ship coming back within 10 km of a beacon after being further out opens that
  beacon's gate (`BeaconRoute`). Turning at the beacon itself would cycle the home gate on every beam.
- **Flying it.** A dynamic selector asks `CircuitFinished` every tick: the circuit done (or gone), then
  `SendPatrolHome`; else `FlyLeg` follows the beam to the leg it picked. The leg number is kept on the
  blackboard, so a fight in between resumes the circuit.
- **Coming home.** `HyperspacePatrol.send_home` releases the claim, which opens the slot again. It assigns TRAVEL
  home and DOCK on the carrier: the travel tree takes the pilot out through the exit, then it lands. Docked, it
  can claim the slot and launch again.
- **Measured** (Sandbox, headless, 2026-12-16). Ran's beacon has one beam, to Sol, so the circuit is three legs.
  The two pilots launched from Babylon 5 at once and went through one opening of the Ran gate.
  - In hyperspace by 215 s. Most of that is the 50 km from Babylon 5 to the gate, flown at 250 m/s.
  - Circuit flown by 365 s, home through the exit by 430 s.
  - Landed at 662 s and 719 s. Babylon 5's deck queue took one at a time, and one clearance lapsed.
  - The two reopened slots were taken by the next pair as soon as the first pair was sent home, so two
    fighters stay on the circuit.
- **Testbox** has no NPC pilots aboard Babylon 5, so its posting waits for none.
- Tests: `test_hyperspace_patrol.gd`.

## Reinforcing another system (slice 6)

Code: `ai/threat_memory.gd` (`ThreatMemory`), `ai/commander_reinforce.gd` (`CommanderReinforce`),
`ai/hunt_search.gd` (`HuntSearch`), `ai/trees/reinforce.tres`, `ai/tasks/reinforce/`. Owner, 2026-12-16 and
2026-12-22.

- **Remembering.** A contact's own memory and HUD ghost last 60 s; help takes minutes to arrive. So each
  faction also remembers which systems had hostiles (`Faction.system_threats`), for 20 minutes, or until they
  are seen elsewhere, seen destroyed, or looked for and not found.
  - Only what its side's ship sensors saw goes in. Gates have no sensors.
  - Places are kept relative to the system's jump gate. Sol's gate and stations ride round Jupiter with Io at
    kilometres a second, so a point in the system's own space is left behind at once.
  - Nothing more than 400 km from the gate is remembered: nobody could get there. In the Sandbox that leaves
    out Europa, Ganymede and Callisto, which are hours from the gate.
  - It is not saved (the posting is). After a restart the pilots out are sent home, unless the hostiles are seen again.
- **When help is sent.** Only when the hostiles outnumber the fighters there (owner, 2026-12-22): armed ships
  flying, and the pilots of carriers and stations with a fighter to launch in, within 20 km of where a hostile
  was last seen. Only to a system where its side owns a ship, station or gate.
- **How many.** As many as they are short, up to doctrine's `reinforce_fighters` (0 by default; Babylon 5 in the
  Sandbox: 2). Pilots its own patrols still want stay. A pilot killed
  leaves its place to another. With too few to go round, `UtilityScorer` puts the
  system that is shorter, and whose sighting is fresher, first.
- **The order.** One REINFORCE posting per system, for the carrier's air group. A pilot keeps that one claim
  for the whole trip, so its slot stays taken. Players may take it.
  - The hunt over, the posting is called off, commander or not. A new commander takes over the last one's.
  - Once taken it stands until the threat is gone, even if they are no longer outnumbered.
- **Getting there.** `reinforce.tres` runs travel.tres itself as a subtree, with the system to help as the
  destination.
- **The hunt** (`HuntSystem`). It flies to where the hostile seen last was, then to six points 10 km round
  about. Found within `intercept_range`, the fight tree takes over. A place searched in vain is no threat any
  more; then the next one.
- **Coming home.** TRAVEL and DOCK, as a hyperspace patrol (`HyperspacePatrol.send_home`): when its hunt ends,
  when it is too damaged to fight (another may take its place), or when the commander sees no threat left. A player is only told to dock.
- Tests: `test_reinforce.gd`.
