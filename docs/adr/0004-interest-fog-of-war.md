# The server tells each client only about ships its side's sensors see

The server tells each client about the ships in its player's system that the player's side can see, plus the ship the player is aboard, so a ship a client doesn't know does not exist there. The owner's design has a faction share its fog of war with its own ships and, by diplomacy, with others, and lets a ship be kept out of the shared picture; that cannot be expressed by a fixed radius around each client. The rule is in `network/interest.gd` and `FogOfWar`, and is the owner's design (2026-11-25), not yet fully built.
