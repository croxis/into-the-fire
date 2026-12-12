# Run on a custom Godot 4.8 build with double precision and manual zone stepping

The game needs double-precision world coordinates, LimboAI's behaviour-tree and state-machine classes as engine modules, and a physics-stepping patch (godot PR 76462) so each star system's physics space is stepped by `ZoneStepper` rather than by the engine. Stock Godot will not open the project correctly, so engine changes live in godot-custom and are pinned by its `versions.env`.
