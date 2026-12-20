import Init

namespace InvisibleWorld.Symbolic

/-- Exact rational coordinates for the algebra underlying the symbolic predicates.
This model does not include floating-point evaluation or polygon membership. -/
structure Point2 where
  x : Rat
  y : Rat
  deriving DecidableEq, Repr

def pointAlong (point direction : Point2) (epsilon : Rat) : Point2 :=
  ⟨point.x + epsilon * direction.x, point.y + epsilon * direction.y⟩

/-- The determinant used by the exact orientation branch in Dart. -/
def orientation (a b point : Point2) : Rat :=
  (a.x - point.x) * (b.y - point.y) -
    (a.y - point.y) * (b.x - point.x)

/-- The derivative used when the orientation's constant term is zero. -/
def directionOrientation (a b direction : Point2) : Rat :=
  (b.x - a.x) * direction.y - (b.y - a.y) * direction.x

/-- Moving the query point along a fixed direction gives an affine determinant. -/
theorem orientation_affine (a b point direction : Point2) (epsilon : Rat) :
    orientation a b (pointAlong point direction epsilon) =
      orientation a b point + epsilon * directionOrientation a b direction := by
  simp only [orientation, directionOrientation, pointAlong]
  grind

def sign (value : Rat) : Int :=
  if value < 0 then -1 else if value > 0 then 1 else 0

/-- Use the constant sign unless it vanishes, then use the derivative sign. -/
def oneSidedSign (constant derivative : Rat) : Int :=
  if constant = 0 then sign derivative else sign constant

def magnitude (value : Rat) : Rat :=
  if value < 0 then -value else value

private theorem magnitude_nonnegative (value : Rat) : 0 ≤ magnitude value := by
  unfold magnitude
  split <;> grind

private theorem magnitude_bounds (value : Rat) :
    -magnitude value ≤ value ∧ value ≤ magnitude value := by
  unfold magnitude
  split <;> grind

/-- A constructive neighborhood for the positive-epsilon sign rule.
When the constant vanishes, every positive epsilon has the derivative's sign;
the radius of one is merely a convenient positive neighborhood. -/
def stabilityRadius (constant derivative : Rat) : Rat :=
  if constant = 0 then 1 else magnitude constant / (magnitude derivative + 1)

theorem stabilityRadius_positive (constant derivative : Rat) :
    0 < stabilityRadius constant derivative := by
  by_cases hconstant : constant = 0
  · simp only [stabilityRadius, hconstant, ↓reduceIte]
    decide
  · have hnum : 0 < magnitude constant := by
      unfold magnitude
      split <;> grind
    have hden : 0 < magnitude derivative + 1 := by
      have := magnitude_nonnegative derivative
      grind
    simp only [stabilityRadius, hconstant, ↓reduceIte]
    apply (Rat.lt_div_iff hden).2
    simpa using hnum

theorem sign_positive_mul (epsilon derivative : Rat) (hpositive : 0 < epsilon) :
    sign (epsilon * derivative) = sign derivative := by
  simp only [sign, Rat.mul_neg_iff_of_pos_left hpositive,
    Rat.mul_pos_iff_of_pos_left hpositive]

/-- The first nonzero coefficient determines the sign throughout an explicit
positive neighborhood, including the identically-zero case. -/
theorem affine_sign_of_small_positive (constant derivative epsilon : Rat)
    (hpositive : 0 < epsilon)
    (hsmall : epsilon < stabilityRadius constant derivative) :
    sign (constant + epsilon * derivative) = oneSidedSign constant derivative := by
  by_cases hconstant : constant = 0
  · simpa [hconstant, oneSidedSign, Rat.zero_add] using
      sign_positive_mul epsilon derivative hpositive
  · have hden : 0 < magnitude derivative + 1 := by
      have := magnitude_nonnegative derivative
      grind
    have hscaled : epsilon * (magnitude derivative + 1) < magnitude constant := by
      apply (Rat.lt_div_iff hden).1
      simpa [stabilityRadius, hconstant] using hsmall
    have hlower := Rat.mul_le_mul_of_nonneg_left
      (magnitude_bounds derivative).1 (Rat.le_of_lt hpositive)
    have hupper := Rat.mul_le_mul_of_nonneg_left
      (magnitude_bounds derivative).2 (Rat.le_of_lt hpositive)
    simp only [oneSidedSign, hconstant, ↓reduceIte]
    by_cases hnegative : constant < 0
    · have hmag : magnitude constant = -constant := by simp [magnitude, hnegative]
      have haffine : constant + epsilon * derivative < 0 := by grind
      simp [sign, hnegative, haffine]
    · have hmag : magnitude constant = constant := by simp [magnitude, hnegative]
      have hcpositive : 0 < constant := by grind
      have haffine : 0 < constant + epsilon * derivative := by grind
      have haffineNotNegative : ¬constant + epsilon * derivative < 0 := by grind
      simp [sign, hnegative, hcpositive, haffine, haffineNotNegative]

/-- The orientation's constant/derivative rule is valid on a concrete interval
of positive perturbations, rather than at one sampled epsilon. -/
theorem orientation_sign_of_small_positive
    (a b point direction : Point2) (epsilon : Rat)
    (hpositive : 0 < epsilon)
    (hsmall : epsilon < stabilityRadius
      (orientation a b point) (directionOrientation a b direction)) :
    sign (orientation a b (pointAlong point direction epsilon)) =
      oneSidedSign (orientation a b point) (directionOrientation a b direction) := by
  rw [orientation_affine]
  exact affine_sign_of_small_positive _ _ epsilon hpositive hsmall

/-- Exact rational counterpart of Dart's `_limitCompare` branch order. -/
def limitCompare (value derivative boundary : Rat) : Int :=
  if value < boundary then -1 else
  if value > boundary then 1 else
  if derivative < 0 then -1 else
  if derivative > 0 then 1 else 0

theorem limitCompare_eq_oneSidedSign (value derivative boundary : Rat) :
    limitCompare value derivative boundary =
      oneSidedSign (value - boundary) derivative := by
  unfold limitCompare oneSidedSign sign
  grind

/-- The coordinate comparison agrees with every positive perturbation in the
explicit neighborhood, including equality with zero derivative. -/
theorem limitCompare_of_small_positive (value derivative boundary epsilon : Rat)
    (hpositive : 0 < epsilon)
    (hsmall : epsilon < stabilityRadius (value - boundary) derivative) :
    sign ((value + epsilon * derivative) - boundary) =
      limitCompare value derivative boundary := by
  rw [limitCompare_eq_oneSidedSign]
  have halgebra : (value + epsilon * derivative) - boundary =
      (value - boundary) + epsilon * derivative := by grind
  rw [halgebra]
  exact affine_sign_of_small_positive _ _ epsilon hpositive hsmall

theorem oneSidedSign_zero_iff (constant derivative : Rat) :
    oneSidedSign constant derivative = 0 ↔ constant = 0 ∧ derivative = 0 := by
  unfold oneSidedSign sign
  grind

/-- An eventual-sign statement with the positive witness provided by
`stabilityRadius`, so no choice of an unspecified infinitesimal is needed. -/
theorem orientation_eventually_has_oneSidedSign (a b point direction : Point2) :
    ∃ radius : Rat, 0 < radius ∧ ∀ epsilon : Rat, 0 < epsilon → epsilon < radius →
      sign (orientation a b (pointAlong point direction epsilon)) =
        oneSidedSign (orientation a b point) (directionOrientation a b direction) := by
  exact ⟨stabilityRadius (orientation a b point) (directionOrientation a b direction),
    stabilityRadius_positive _ _,
    fun epsilon hpositive hsmall =>
      orientation_sign_of_small_positive a b point direction epsilon hpositive hsmall⟩

end InvisibleWorld.Symbolic
