import Init

/-!
Exact rational geometry corresponding to the ordinary-crossing calculations in
`lib/visibility/quantitative_visibility.dart`. These theorems establish algebraic
properties of those formulas, not floating-point or whole-renderer correctness.
In particular, numerical tolerances, event enumeration, polygon membership and
the corner-correction procedure are outside this module's claims.
-/

namespace InvisibleWorld.Geometry

structure Vec3 where
  x : Rat
  y : Rat
  z : Rat
  deriving DecidableEq, Repr

namespace Vec3

theorem ext {a b : Vec3} (hx : a.x = b.x) (hy : a.y = b.y)
    (hz : a.z = b.z) : a = b := by
  cases a
  cases b
  simp_all

def add (a b : Vec3) : Vec3 := ⟨a.x + b.x, a.y + b.y, a.z + b.z⟩
def sub (a b : Vec3) : Vec3 := ⟨a.x - b.x, a.y - b.y, a.z - b.z⟩
def scale (s : Rat) (v : Vec3) : Vec3 := ⟨s * v.x, s * v.y, s * v.z⟩
def dot (a b : Vec3) : Rat := a.x * b.x + a.y * b.y + a.z * b.z
def cross (a b : Vec3) : Vec3 :=
  ⟨a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z,
   a.x * b.y - a.y * b.x⟩
def normSq (a : Vec3) : Rat := dot a a

end Vec3

open Vec3

set_option maxHeartbeats 1000000

theorem normSq_nonnegative (v : Vec3) : 0 ≤ normSq v := by
  have hx : 0 ≤ v.x ^ 2 := Lean.Grind.OrderedRing.sq_nonneg
  have hy : 0 ≤ v.y ^ 2 := Lean.Grind.OrderedRing.sq_nonneg
  have hz : 0 ≤ v.z ^ 2 := Lean.Grind.OrderedRing.sq_nonneg
  simp only [normSq, dot]
  grind

theorem normSq_positive (v : Vec3) (h : normSq v ≠ 0) : 0 < normSq v := by
  have hn := normSq_nonnegative v
  grind

/-- `_crossingParameter`, before its endpoint and finite-value checks. -/
def crossingParameter (da db : Rat) : Rat := da / (da - db)

def segmentPoint (a b : Vec3) (t : Rat) : Vec3 := add a (scale t (sub b a))

theorem segmentPoint_plane_value (n a b : Vec3) (t : Rat) :
    dot n (segmentPoint a b t) = dot n a + (dot n b - dot n a) * t := by
  simp only [segmentPoint, dot, add, scale, sub]
  grind

/-- The parameter actually solves the affine contour-plane equation. -/
theorem crossingParameter_solves (da db : Rat) (h : da - db ≠ 0) :
    da + (db - da) * crossingParameter da db = 0 := by
  unfold crossingParameter
  grind

/-- A transverse contour-plane crossing has only one possible parameter. -/
theorem crossingParameter_unique (da db t : Rat) (h : da - db ≠ 0)
    (ht : da + (db - da) * t = 0) : t = crossingParameter da db := by
  have hs := crossingParameter_solves da db h
  grind

/-- Nonzero rescaling of a contour-plane equation leaves its crossing fixed.
This covers exact rational rescaling, not floating-point normalization error. -/
theorem crossingParameter_rescale (da db s : Rat)
    (hs : s ≠ 0) (hd : da - db ≠ 0) :
    crossingParameter (s * da) (s * db) = crossingParameter da db := by
  unfold crossingParameter
  grind

/-- Composes the scalar root formula with the actual three-dimensional line. -/
theorem crossingParameter_point_on_plane (n a b : Vec3)
    (h : dot n a - dot n b ≠ 0) :
    dot n (segmentPoint a b (crossingParameter (dot n a) (dot n b))) = 0 := by
  rw [segmentPoint_plane_value]
  exact crossingParameter_solves (dot n a) (dot n b) h

/-- A positive-to-negative pair crosses strictly inside the target segment. -/
theorem crossingParameter_interior_pos_neg (da db : Rat)
    (ha : 0 < da) (hb : db < 0) :
    0 < crossingParameter da db ∧ crossingParameter da db < 1 := by
  have hd : 0 < da - db := by grind
  unfold crossingParameter
  constructor
  · apply (Rat.lt_div_iff hd).2
    grind
  · apply (Rat.div_lt_iff hd).2
    grind

/-- A negative-to-positive pair also crosses strictly inside the segment. -/
theorem crossingParameter_interior_neg_pos (da db : Rat)
    (ha : da < 0) (hb : 0 < db) :
    0 < crossingParameter da db ∧ crossingParameter da db < 1 := by
  have h := crossingParameter_interior_pos_neg (-da) (-db) (by grind) (by grind)
  have heq : crossingParameter da db = crossingParameter (-da) (-db) := by
    unfold crossingParameter
    grind
  rw [heq]
  exact h

/-- Same-side endpoints cannot hide a strict interior plane crossing. -/
theorem sameSide_no_interior_root (da db t : Rat)
    (hs : (0 ≤ da ∧ 0 ≤ db) ∨ (da ≤ 0 ∧ db ≤ 0))
    (hn : da - db ≠ 0) (ht0 : 0 < t) (ht1 : t < 1) :
    da + (db - da) * t ≠ 0 := by
  have weighted_pos (a b : Rat) (ha : 0 ≤ a) (hb : 0 ≤ b)
      (hab : a - b ≠ 0) : 0 < (1 - t) * a + t * b := by
    have ht : 0 < 1 - t := by grind
    by_cases hz : a = 0
    · have hbp : 0 < b := by grind
      have hterm := Rat.mul_pos ht0 hbp
      grind
    · have hap : 0 < a := by grind
      have hfirst := Rat.mul_pos ht hap
      have hsecond := Rat.mul_nonneg (show 0 ≤ t by grind) hb
      grind
  intro hroot
  cases hs with
  | inl hp =>
    have hpos := weighted_pos da db hp.1 hp.2 hn
    grind
  | inr hp =>
    have hpos := weighted_pos (-da) (-db) (by grind) (by grind) (by grind)
    grind

/-- Contour-edge parameter computed by `_nearerContourParameter`. -/
def contourParameter (c r e : Vec3) : Rat :=
  dot (cross c r) (cross r e) / normSq (cross r e)

/-- Eye-ray depth computed by `_nearerContourParameter`. -/
def depthParameter (c r e : Vec3) : Rat :=
  dot (cross c e) (cross r e) / normSq (cross r e)

/-- An exact decomposition; its final term measures failure of coplanarity. -/
theorem ray_contour_decomposition (c r e : Vec3) :
    add
      (sub (scale (dot (cross c e) (cross r e)) r)
        (scale (dot (cross c r) (cross r e)) e))
      (scale (dot c (cross r e)) (cross r e)) =
      scale (normSq (cross r e)) c := by
  apply Vec3.ext <;> simp only [add, sub, scale, dot, cross, normSq] <;> grind

/-- Under genuine coplanarity the two formulas locate the intersection itself. -/
theorem ray_contour_intersection (c r e : Vec3)
    (hn : normSq (cross r e) ≠ 0) (hc : dot c (cross r e) = 0) :
    scale (depthParameter c r e) r = add c (scale (contourParameter c r e) e) := by
  have hd := ray_contour_decomposition c r e
  have hx := congrArg Vec3.x hd
  have hy := congrArg Vec3.y hd
  have hz := congrArg Vec3.z hd
  simp only [add, sub, scale, hc] at hx hy hz
  apply Vec3.ext <;> simp only [add, scale, depthParameter, contourParameter] <;> grind

private theorem depth_numerator_of_parameters (r e : Vec3) (d u : Rat) :
    dot (cross (sub (scale d r) (scale u e)) e) (cross r e) =
      d * normSq (cross r e) := by
  simp only [dot, cross, sub, scale, normSq]
  grind

private theorem contour_numerator_of_parameters (r e : Vec3) (d u : Rat) :
    dot (cross (sub (scale d r) (scale u e)) r) (cross r e) =
      u * normSq (cross r e) := by
  simp only [dot, cross, sub, scale, normSq]
  grind

/-- Any ray/contour intersection has exactly the parameters computed above. -/
theorem ray_contour_parameters_unique (c r e : Vec3) (d u : Rat)
    (hn : normSq (cross r e) ≠ 0)
    (h : scale d r = add c (scale u e)) :
    d = depthParameter c r e ∧ u = contourParameter c r e := by
  have hx := congrArg Vec3.x h
  have hy := congrArg Vec3.y h
  have hz := congrArg Vec3.z h
  have heq : c = sub (scale d r) (scale u e) := by
    apply Vec3.ext <;> simp only [add, sub, scale] at * <;> grind
  unfold depthParameter contourParameter
  rw [heq, depth_numerator_of_parameters, contour_numerator_of_parameters]
  constructor <;> symm <;> exact Rat.mul_div_cancel hn

/-- Crossing the eye/contour plane supplies the required coplanarity. -/
theorem contour_plane_coplanarity (c r e : Vec3)
    (h : dot (cross c (add c e)) r = 0) : dot c (cross r e) = 0 := by
  simp only [dot, cross, add] at *
  grind

/-- The eye-relative target ray at the computed contour-plane crossing. -/
def contourCrossingRay (c e a b : Vec3) : Vec3 :=
  let plane := cross c (add c e)
  segmentPoint a b (crossingParameter (dot plane a) (dot plane b))

/-- Composition of the production plane-root and ray/contour parameter formulas.
Coplanarity is derived from the computed root rather than assumed here. -/
theorem computed_contour_crossing_intersection (c e a b : Vec3)
    (ht : dot (cross c (add c e)) a - dot (cross c (add c e)) b ≠ 0)
    (hn : normSq (cross (contourCrossingRay c e a b) e) ≠ 0) :
    scale (depthParameter c (contourCrossingRay c e a b) e)
        (contourCrossingRay c e a b) =
      add c (scale (contourParameter c (contourCrossingRay c e a b) e) e) := by
  apply ray_contour_intersection c (contourCrossingRay c e a b) e hn
  apply contour_plane_coplanarity
  exact crossingParameter_point_on_plane (cross c (add c e)) a b ht

/-- Face-plane projection, expressed relative to a point on the face.
`q = eye - contour.a`, `r = target - eye`. -/
def projectedRelative (n q r : Vec3) : Vec3 :=
  sub q (scale (dot n q / dot n r) r)

/-- The projected point really is in the plane through the relative origin. -/
theorem projectedRelative_on_plane (n q r : Vec3) (hr : dot n r ≠ 0) :
    dot n (projectedRelative n q r) = 0 := by
  simp only [projectedRelative, dot, sub, scale] at *
  grind

/-- Figure 5's oriented triple product at the projected preceding point. -/
def vorticity (n e q r : Vec3) : Rat :=
  dot (cross e (projectedRelative n q r)) n

/-- The contour-plane value whose sign changes at an ordinary crossing. -/
def contourPlaneValue (e q r : Vec3) : Rat := dot (cross e q) r

/-- Algebraic link between Figure 5 vorticity and the actual contour plane.
The tangent hypothesis says the contour edge lies in its face plane. -/
theorem figure5_vorticity_identity (n e q r : Vec3)
    (he : dot n e = 0) (hr : dot n r ≠ 0) :
    vorticity n e q r = normSq n * contourPlaneValue e q r / dot n r := by
  simp only [vorticity, projectedRelative, contourPlaneValue, normSq,
    dot, cross, sub, scale] at *
  grind

/-- With the face-projection denominator negative, the two signs are opposite.
This is a sign theorem about the geometric formulas, not yet a theorem about
polygon membership or the complete visibility sweep. -/
theorem figure5_vorticity_signs (n e q r : Vec3)
    (he : dot n e = 0) (hn : normSq n ≠ 0) (hr : dot n r < 0) :
    (0 < vorticity n e q r ↔ contourPlaneValue e q r < 0) ∧
    (vorticity n e q r < 0 ↔ 0 < contourPlaneValue e q r) := by
  have hr0 : dot n r ≠ 0 := by grind
  have hnpos := normSq_positive n hn
  have hneg : 0 < -dot n r := by grind
  have hv := figure5_vorticity_identity n e q r he hr0
  have hm : vorticity n e q r * (-dot n r) =
      normSq n * (-contourPlaneValue e q r) := by grind
  have hlp := Rat.mul_pos_iff_of_pos_right (a := vorticity n e q r) hneg
  have hrp := Rat.mul_pos_iff_of_pos_left (b := -contourPlaneValue e q r) hnpos
  have hln := Rat.mul_neg_iff_of_pos_right (a := vorticity n e q r) hneg
  have hrn := Rat.mul_neg_iff_of_pos_left (b := -contourPlaneValue e q r) hnpos
  grind

/-- The sign branches used by `_crossingChange`. -/
def figure5Change (sense : Rat) : Int :=
  if sense > 0 then -1 else if sense < 0 then 1 else 0

def rationalSign (value : Rat) : Int :=
  if value > 0 then 1 else if value < 0 then -1 else 0

/-- The Figure 5 branch result agrees with the contour-plane sign at the
preceding point under the stated front-facing projection conditions. -/
theorem figure5Change_eq_contour_sign (n e q r : Vec3)
    (he : dot n e = 0) (hn : normSq n ≠ 0) (hr : dot n r < 0) :
    figure5Change (vorticity n e q r) = rationalSign (contourPlaneValue e q r) := by
  have hs := figure5_vorticity_signs n e q r he hn hr
  unfold figure5Change rationalSign
  grind

/-- The tangent direction computed by `_vertexLimit`. Here `r = vertex - eye`. -/
def projectedDirection (n r d : Vec3) : Vec3 :=
  sub d (scale (dot n d / dot n r) r)

theorem projectedDirection_tangent (n r d : Vec3) (hr : dot n r ≠ 0) :
    dot n (projectedDirection n r d) = 0 := by
  simp only [projectedDirection, dot, sub, scale] at *
  grind

/-- Actual face-plane projection of `vertex + epsilon * d`, relative to vertex.
The face plane passes through that vertex. -/
def vertexProjectionOffset (n r d : Vec3) (epsilon : Rat) : Vec3 :=
  sub
    (scale (dot n r / dot n (add r (scale epsilon d)))
      (add r (scale epsilon d))) r

/-- The perspective projection lies exactly on the symbolic tangent direction,
with an explicit parameter factor. Positivity of that factor is a separate
condition; this identity does not silently assume a one-sided neighborhood. -/
theorem vertex_projection_identity (n r d : Vec3) (epsilon : Rat)
    (hr : dot n r ≠ 0) (hden : dot n (add r (scale epsilon d)) ≠ 0) :
    vertexProjectionOffset n r d epsilon =
      scale (epsilon * dot n r / dot n (add r (scale epsilon d)))
        (projectedDirection n r d) := by
  apply Vec3.ext <;>
    simp only [vertexProjectionOffset, projectedDirection, add, sub, scale, dot] at * <;>
    grind

end InvisibleWorld.Geometry
