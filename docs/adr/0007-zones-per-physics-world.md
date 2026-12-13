# Split the world into zones, each with its own origin and physics space

Doubles lose position resolution as distance from the origin grows: about 2 mm at 100 AU and 25 cm at 10,000 AU. So each separate physics world is a zone with its own origin, a star system is one zone at true scale, and far regions get zones of their own. Ships move between zones on the server, and the player never sees an origin shift. Zones refer to each other by entity ID, not by node reference, which keeps a later multi-process server possible (`documentation/netcode.md`, design doc "World model: zones").
