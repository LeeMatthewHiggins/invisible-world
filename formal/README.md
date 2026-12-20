# Lean verification

This package verifies selected mathematical components of the Appel demo and
checks finite traces produced by its Dart solver. It is **not a full formal
verification of the renderer**. The production implementation is unchanged.

## Proven mathematics

The package uses Lean 4.36.0 and its standard library, with no external proof
library dependencies. Geometry is modeled over exact rational numbers.

| Module | Checked statements | Dart counterpart |
| --- | --- | --- |
| [Geometry](InvisibleWorld/Geometry.lean) | The contour-plane parameter solves the line/plane equation uniquely; opposite-side endpoints give an interior crossing; same-side rejection is valid under transversality. The ray/contour parameters locate the actual intersection and are unique. Figure 5 vorticity has the stated algebraic relationship to the contour plane. The projected vertex direction is tangent and satisfies the perspective projection identity. | `_crossingParameter`, `_nearerContourParameter`, `_crossingChange`, `_vertexLimit` in [quantitative_visibility.dart](../lib/visibility/quantitative_visibility.dart) |
| [Symbolic](InvisibleWorld/Symbolic.lean) | Orientation is affine in a positive perturbation. The first nonzero constant/derivative coefficient determines its sign throughout an explicit positive neighborhood. The coordinate comparison follows the same rule, including the identically-zero case. | `_orientation`, `_directionOrientation`, `_limitCompare` in [paper_membership.dart](../lib/paper_membership.dart) |
| [Sweep](InvisibleWorld/Sweep.lean) | Strictly ordered cuts produce positive, contiguous, nonoverlapping half-open spans covering the input interval. With a correct seed and events matching independently supplied sheet states, propagated counts equal fresh blocker counts, remain between zero and the number of sheets, and are zero exactly when no sheet blocks the interval. | The event-to-span loop in `QuantitativeVisibility.trace` and the renderer's zero-count choice |

The hypotheses are part of each theorem. Intersection formulas need nonzero
denominators; vorticity identities need a tangent contour edge; the sign
consequence needs the specified face-projection direction. The symbolic result
provides a concrete positive radius, rather than testing one chosen epsilon.

The sweep's semantic specification counts Boolean occluding-sheet states supplied
independently for each interval. `eventsMatchStates` explicitly assumes the
geometric detector has found the complete, correct state changes. The proof does
not establish that assumption. Half-open endpoint ownership is a bookkeeping
convention; it does not decide visibility at every singular geometric point.

## Connection to the Dart implementation

[export_lean_cases_test.dart](../tool/export_lean_cases_test.dart) calls the real
`QuantitativeVisibility.trace`, then emits Lean statements comparing its actual
seed, events and spans with the proved sweep. It also checks strict cut order
and instantiates the partition theorem for the actual emitted spans.

Fixtures include independently predicted single and stacked sheets, empty scenes,
reversed traversal, corners, endpoint transfers, and sampled material intervals
from the playground above and below. All four combinations of contour and face
bounds are exercised, with coverage assertions ensuring the contour index is
active and that signed events, corner corrections and endpoint transfers occur.

Positions are exported as their complete IEEE-754 bit patterns and used as
natural-number order labels. The Lean sweep copies these positions; it does not
recompute floating-point intersections or prove a general IEEE-754 ordering rule.
Exact fixtures use exact parameter comparisons. Additional rounded fixtures retain
an explicit `1e-15` comparison tolerance for analytically expected parameters,
while their generated certificates still use the actual unrounded output bits.

These are **finite conformance tests**, not a universal proof that Dart refines
Lean. They directly connect production traces to the sweep model. The geometric
and symbolic modules are separately proved formulas whose correspondence to the
Dart source must still be reviewed. Existing independent geometry/ray tests remain
part of verification.

## Run

Install Lean through [elan](https://lean-lang.org/install/manual/) and a Flutter
SDK, then run from the repository root:

```sh
python3 tool/verify_lean.py
```

If tools are outside `PATH`, pass `--lake /path/to/lake` or
`--flutter /path/to/flutter`. For mathematical proofs without Flutter:

```sh
python3 tool/verify_lean.py --proofs-only
```

The driver builds the library, audits theorem dependencies, regenerates the Dart
certificates, and asks Lean's kernel to check them. Generated files live under
`formal/Generated/` and are intentionally not committed.

Warnings are errors. The axiom audit allows only Lean's standard `propext`,
`Classical.choice`, and `Quot.sound` axioms. The driver also verifies that the
checker rejects deliberately unfinished proofs, custom proof axioms, and proofs
that rely on native-evaluation axioms. The mathematical library uses none of
those shortcuts.

[CI](../.github/workflows/verify.yml) runs the mathematical library through
sandboxed `lake check --paranoid` on Linux, using the toolchain's bundled kernel
checkers, then runs Flutter analysis/tests and the regenerated conformance checks.
The local macOS command performs the normal Lean kernel and axiom checks; it does
not run that Linux sandbox. See Lean's [proof validation guide](https://lean-lang.org/doc/reference/latest/ValidatingProofs/)
for the distinction between proof checking and judging whether a statement
captures its intended meaning.

## Remaining obligations

A complete verification would also need to establish:

- Valid input geometry, topology, winding, holes and material-surface identity.
- Floating-point error bounds, the fast orientation filter, dyadic decoding,
  normalization, overflow, and agreement with Dart's numeric/runtime semantics.
- Soundness and completeness of contour enumeration, candidate pruning and
  depth tests, including their numerical cutoffs.
- Correctness of merging events within `1e-12`; the exact-rational proofs do not
  justify treating distinct nearby crossings as identical.
- Correct initial counts, complete incident-face sets, corner corrections,
  endpoint-cache eligibility and material-edge remapping.
- The full polygon parity/occlusion argument, near-plane clipping, projection,
  Canvas commands, and browser rasterization.

Lean checks the stated model under its assumptions. Source-to-model fidelity,
proof scope, toolchain trust and the remaining implementation layers still need
review. This package is a foundation for extending those guarantees, not a claim
that the whole demo or the original paper has been completely formalized.

The mathematical context is Appel's [1967 paper](https://doi.org/10.1145/800196.806007).
