# Cosmo Skirt

<p>
  <a href="https://nostalgic.llll-ll.com"><img src="https://api.nostalgic.llll-ll.com/visit?action=increment&id=github-5234a157&format=image&theme=github" alt="Visitors" align="middle"></a>
  <a href="https://nostalgic.llll-ll.com/yokoso"><img src="https://api.nostalgic.llll-ll.com/yokoso?action=get&id=github-5234a157&format=image" alt="Welcome" align="middle"></a>
</p>

Cosmo Skirt is a browser-first social VR concept built in Godot: a seamless world at the hem of the universe (a skirt) where the default medium is outer space itself. Residents claim drifting asteroids, seed them with moss to build air, plant potatoes for food and propellant gas, and burn the gas to move their whole home rock through space. Godot only (no Unity), automatic guest entry (no accounts), Japan-led. The full concept, naming history and phased plan live in the notes repo at `.agasteer/notes/dev/cosmo-skirt.md`.

Today it is a playable single-player prototype: you are a chibi mascot in a kimono spacesuit and skirt, walking and drifting around a procedural asteroid under a half-star sky.

## Play

Click the game view to capture the mouse (Esc releases it). WASD moves, mouse looks, Space / C rise and sink in zero-G, Shift dashes, Q shifts to the aim point, V toggles TPS/FPS, X changes the face, E / F / G run the ecosystem (moss, potatoes, burn gas to move the rock). On touch: left-half drag moves, right-half drag looks. The in-game cheat-sheet (bottom, above the hand-tool band) and the full input table are in [docs/hud.md](docs/hud.md).

## Develop

- Godot 4.8 stable, GL Compatibility, Web export with thread support off. Open the project in the editor, or run headless checks (see [docs/verification.md](docs/verification.md)): `godot --headless --path . --import`, then `godot --headless --path . res://tools_shots/func_check.tscn`.
- Web build: `godot --headless --path . --export-release "Web" build/web/index.html`; serve it over HTTP(S), not `file://`.
- Deploy: every push to `main` builds and deploys to Cloudflare Pages ([docs/web-deploy.md](docs/web-deploy.md)). CI first runs the font check `uv run --with fonttools --with brotli python3 tools/build_font.py --check`, which fails if code uses a glyph the bundled Japanese font lacks.
- Performance: one configuration for every device, no quality settings ([docs/performance.md](docs/performance.md)).

## Documentation

`docs/` holds only what is implemented today (specs, constants, measurements, how to verify). Ideas, history and open work live in GitHub Issues.

| Page | Contents |
|---|---|
| [docs/world.md](docs/world.md) | sky (stars, nebulae, galaxies, meteors, comet), asteroid, uchumushi, ecosystem loop |
| [docs/costume.md](docs/costume.md) | avatar: kimono spacesuit, face and mask, hagoromo, skirt, cat ears |
| [docs/movement.md](docs/movement.md) | transparent-ground facet, dash, shift, touch controls |
| [docs/camera.md](docs/camera.md) | TPS camera design and measurements |
| [docs/hud.md](docs/hud.md) | meters, status text, cheat-sheet and input table |
| [docs/hud-view.md](docs/hud-view.md) | direction tapes and minimap |
| [docs/ui.md](docs/ui.md) | UI scale and the settings popup |
| [docs/fades.md](docs/fades.md) | gentle appear/vanish rules and their constants |
| [docs/performance.md](docs/performance.md) | render settings, budget, benchmarks |
| [docs/web-deploy.md](docs/web-deploy.md) | Web export, Cloudflare Pages, wasm gzip shim, bundled font |
| [docs/verification.md](docs/verification.md) | headless checks, `func_check`, screenshot harnesses, agent bridge |

## Contributing

Bug reports and bug-fix pull requests are welcome. By sending one you agree that kako-jun may use, modify and redistribute it.

## Author

kako-jun — <https://llll-ll.com> / <https://github.com/kako-jun>

## License

Copyright (c) 2026 kako-jun. All rights reserved. See [LICENSE](LICENSE).

Third-party materials (code, fonts, images, data) remain under their own licenses.
