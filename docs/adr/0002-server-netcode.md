# Server-authoritative netcode over ENet with DTLS and Godot's high-level multiplayer

The server runs the real simulation and decides every outcome; a client sends its player's input and shows what the server confirms. Transport is ENet, encrypted with DTLS and pinned certificates, through Godot's high-level multiplayer (RPCs, spawner, synchronizer). netfox supplies the tick clock and time sync with its rollback disabled, so prediction, snapshots and interest management are the game's own (`documentation/netcode.md`).
