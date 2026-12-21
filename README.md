# INVISIBLE WORLD

An interactive explanation of Arthur Appel's 1967 paper, *The Notion of Quantitative Invisibility and the Machine Rendering of Solids*.

Explore the island, use the Visibility Lab to inspect a line behind opaque solids, or follow the Paper section's three explanatory scenes. The game, scene geometry, diagrams, and interface use Flutter `Canvas` through `CustomPainter`.

The playground opens in **Visible Only**, drawing only edge intervals with QI = 0. **QI Colors** reveals hidden intervals and their counts; **Wireframe** shows the edges before visibility removal.

## Play

| Input | Action |
| --- | --- |
| WASD or arrow keys | Move |
| Space | Jump |
| Shift | Sprint |
| Drag | Orbit the camera |
| Mouse wheel | Zoom |
| R | Reset |
| V | Cycle rendering modes |
| 1 / 2 / 3 | Playground / Visibility Lab / Paper |
| P | Pause or resume |
| C | Toggle overview / follow camera |

The interface includes on-screen controls. Select `?` for the controls and objective. The lab's probe shows how quantitative invisibility changes along an edge, including a concave L-solid. Move the probe to inspect a signed event and its contributing contour.

## The paper

Quantitative invisibility (QI) counts the front-facing surface sheets hiding a point from the eye. A point is visible when QI is zero. Appel measures an initial count, then updates it as a line passes behind contours: entering occlusion adds one and leaving subtracts one. With two overlapping blockers, an edge can have the counts `0 → 1 → 2 → 1 → 0`.

The demo's visible-only and QI-color views use contour propagation over planar faces. The playground uses closed, consistently wound meshes whose material edges do not pierce other faces; the game, camera, physics, and collectibles are additions to the paper's hidden-line drawing method.

- [Original paper, ACM, 1967, pp. 387–393](https://doi.org/10.1145/800196.806007)
- [Original paper scan hosted by Ohio State](https://ohiostate.pressbooks.pub/app/uploads/sites/45/2017/09/appel-hidden.pdf)
- [Original-paper transcription](https://content-animation.org.uk/htmls/appel.htm)

## Develop and verify

Install a stable Flutter SDK with web support, then run:

```sh
flutter pub get
flutter run -d chrome
```

Run the analyzer and automated tests:

```sh
flutter analyze
flutter test
```

Run the optional Dallow code-quality checks with version 0.4.0:

```sh
dart pub global activate dallow 0.4.0
dart pub global run dallow:dallow analyze .
```

Lean proofs cover selected crossing formulas, symbolic limits and conditional QI
propagation. See the [proof scope and verification commands](formal/README.md)
for the guarantees, Dart conformance checks and remaining obligations.

Create the production web bundle:

```sh
python3 tool/prepare_web.py
flutter build web --wasm --release --csp --no-web-resources-cdn --target lib/main.dart
```

Serve `build/web` through an HTTP server to preview the production build.

## Code structure

- `lib/app.dart` connects Flutter lifecycle and input to `DemoModel`.
- `lib/demo_model.dart` owns navigation, camera, input, and animation state.
- `lib/ui/` contains the Canvas painters and shared control layout used by painting, hit testing, and accessibility.
- `lib/world.dart` runs gameplay; `lib/scene/` defines meshes and shared collision geometry.
- `lib/visibility/` implements quantitative invisibility and contour-event processing. `lib/renderer.dart` projects and paints the results.
- `lib/geometry.dart` and `lib/material_geometry.dart` provide geometry primitives and explicit material-geometry validation.
- `test/` covers geometry, visibility against independent ray queries, gameplay, rendering, and interaction regressions.

## Firebase Hosting

The configured project is `invisible-world-20261219`. Firebase Hosting serves the static Flutter bundle from `build/web`. Deployment requires Firebase CLI access to this project.

```sh
firebase login
python3 tool/prepare_web.py
flutter build web --wasm --release --csp --no-web-resources-cdn --target lib/main.dart
firebase deploy --only hosting --project invisible-world-20261219
```

The deployment target is [invisible-world-20261219.web.app](https://invisible-world-20261219.web.app). The [Paper section](https://invisible-world-20261219.web.app/?tab=paper) opens directly from a shared link.

## License

[MIT](LICENSE). Roboto fonts are licensed under Apache 2.0; see [third-party notices](THIRD_PARTY_NOTICES.md).
