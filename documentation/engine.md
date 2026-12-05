# Custom engine

The project needs a custom Godot build; the top-level `CLAUDE.md` lists what it changes.

## Where engine changes live

Engine changes live in the godot-custom repo (usually `../godot-custom`,
https://gitlab.com/croxis/godot-custom):

- `versions.env` pins the Godot release and LimboAI commit.
- `patches/` holds the engine patches.
- Its tagged releases (`<godot version>-itf.<n>`) publish editors, export templates (`.tpz`), Tracy
  templates, `extension_api.json` and the CI image (`ci-image/Dockerfile`).

`.gitlab-ci.yml` uses `registry.gitlab.com/croxis/godot-custom:<release>`; bump it to move CI to a new
release. godot-ci is no longer used.
