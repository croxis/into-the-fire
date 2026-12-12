# Ships have no continuous collision detection

Jolt's CCD sweeps a moving body against others where they are after the step. Beside Babylon 5, which moves 37.6 m a tick, a fighter launched from the Hyperion was swept into the carrier's hull, which moves with it. The owner decided on 2026-12-09 to remove ship CCD and accept the tunnelling risk at high closing speed; carried hulls (`CarriedHull`) and placing ships with `place()` handle the launch case, so don't re-enable ship CCD.
