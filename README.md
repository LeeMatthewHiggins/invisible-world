# INVISIBLE WORLD

An interactive explanation of Arthur Appel's 1967 paper, *The Notion of Quantitative Invisibility and the Machine Rendering of Solids*.

Explore the island, use the Visibility Lab to inspect a line behind opaque solids, or follow the Paper section's three explanatory scenes. The game, scene geometry, diagrams, and interface use Flutter `Canvas` through `CustomPainter`, with no 3D engine or 3D package.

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

The interface includes on-screen controls. Select `?` for the controls and objective. The lab's probe shows how quantitative invisibility changes along an edge.

## The paper

Quantitative invisibility (QI) counts the front-facing surface sheets hiding a point from the eye. A point is visible when QI is zero. Appel measures an initial count, then updates it as a line passes behind contours: entering occlusion adds one and leaving subtracts one. With two overlapping blockers, an edge can have the counts `0 → 1 → 2 → 1 → 0`.

The demo's visible-only and QI-color views use contour propagation over planar faces. Geometry preparation and numerical handling support the interactive scenes; the game, shading, camera, physics, and collectibles are additions to the paper's hidden-line drawing method.

- [Original paper, ACM, 1967, pp. 387–393](https://doi.org/10.1145/800196.806007)
- [Original paper scan hosted by Ohio State](https://ohiostate.pressbooks.pub/app/uploads/sites/45/2017/09/appel-hidden.pdf)
- [Original-paper transcription](https://content-animation.org.uk/htmls/appel.htm)

All game characters and geometry are original procedural artwork. This project is not affiliated with Nintendo or Epic Games.

## License and third-party material

The project code and original artwork are licensed under the [MIT License](LICENSE).
The bundled Roboto fonts retain their separate Apache 2.0 license; see
[third-party notices](THIRD_PARTY_NOTICES.md). Flutter and development dependencies
retain their respective licenses and are installed through the package manager.

This repository contains an implementation and original explanatory scenes, not
a copy, scan, transcription, or extracted figures from Appel's paper. The paper
links above point to external sources. No Nintendo or Epic game assets are included.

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

Create the production web bundle:

```sh
python3 tool/prepare_web.py
flutter build web --wasm --release --csp --no-web-resources-cdn --target lib/main.dart
```

Serve `build/web` through an HTTP server to preview the production build. Development records in `audit/`, `REVIEW.md`, and `paper-notes.md` stay local and are not part of the published site.

## Firebase Hosting

The configured project is `invisible-world-20261219`. Firebase Hosting serves the static Flutter bundle from `build/web`; there is no database, sign-in flow, or Firebase client SDK dependency. Deployment requires Firebase CLI access to this project.

```sh
firebase login
python3 tool/prepare_web.py
flutter build web --wasm --release --csp --no-web-resources-cdn --target lib/main.dart
firebase deploy --only hosting --project invisible-world-20261219
```

The deployment target is [invisible-world-20261219.web.app](https://invisible-world-20261219.web.app). The [Paper section](https://invisible-world-20261219.web.app/?tab=paper) opens directly from a shared link. Retired audit and source URLs redirect there.

`firebase.json` includes browser security headers, SPA routing, and revalidation for application assets. `tool/prepare_web.py` removes obsolete audit/source artifacts from both web inputs and prior builds; Hosting also excludes those paths. The build uses same-origin framework assets and bundled fonts.
