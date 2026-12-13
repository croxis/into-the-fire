# Ships fly through our FlightIntegrator, not Jolt's force integration

`FlightIntegrator` computes ship motion so that a ship's next state can be known without stepping its zone, which own-ship prediction needs when it replays ticks (ADR 0003). It matches Jolt on a free body, and tests check it against Jolt side by side. Ships set their velocities in `_physics_process`, not `_integrate_forces`, because the latter runs after the step and would make thrust a tick late. Jolt still moves ships and resolves contacts, and stations keep Jolt's own integration (commit 91399a3, 2026-11-22).
