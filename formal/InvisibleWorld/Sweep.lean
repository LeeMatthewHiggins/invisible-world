import Init

namespace InvisibleWorld.Sweep

structure Event where
  «at» : Nat
  change : Int
  deriving DecidableEq, Repr

structure Span where
  start : Nat
  stop : Nat
  count : Int
  deriving DecidableEq, Repr

/-- The production sweep's bookkeeping, with exact ordered cut positions.
Natural positions model order and half-open intervals, not Dart floating-point
parameters or the geometric computation of those parameters. -/
def sweep (finish cursor : Nat) (count : Int) : List Event → List Span
  | [] => [⟨cursor, finish, count⟩]
  | event :: events =>
    ⟨cursor, event.«at», count⟩ :: sweep finish event.«at» (count + event.change) events

/-- Every event lies strictly after the previous cut and before the finish. -/
def orderedCuts (finish cursor : Nat) : List Event → Prop
  | [] => cursor < finish
  | event :: events => cursor < event.«at» ∧ orderedCuts finish event.«at» events

/-- Positive spans are contiguous from the supplied start to the finish. -/
def partition (cursor finish : Nat) : List Span → Prop
  | [] => cursor = finish
  | span :: spans =>
    span.start = cursor ∧ span.start < span.stop ∧ partition span.stop finish spans

def contains (span : Span) (position : Nat) : Prop :=
  span.start ≤ position ∧ position < span.stop

theorem sweep_length (finish cursor : Nat) (count : Int) (events : List Event) :
    (sweep finish cursor count events).length = events.length + 1 := by
  induction events generalizing cursor count with
  | nil => rfl
  | cons event events ih => simp [sweep, ih]

theorem orderedCuts_start_lt_finish (finish cursor : Nat) (events : List Event)
    (hordered : orderedCuts finish cursor events) : cursor < finish := by
  induction events generalizing cursor with
  | nil => exact hordered
  | cons event events ih =>
    have htail := ih event.«at» hordered.2
    have hfirst := hordered.1
    omega

theorem sweep_partition (finish cursor : Nat) (count : Int) (events : List Event)
    (hordered : orderedCuts finish cursor events) :
    partition cursor finish (sweep finish cursor count events) := by
  induction events generalizing cursor count with
  | nil => exact ⟨rfl, hordered, rfl⟩
  | cons event events ih =>
    exact ⟨rfl, hordered.1, ih event.«at» (count + event.change) hordered.2⟩

theorem sweep_span_bounds (finish cursor : Nat) (count : Int) (events : List Event)
    (hordered : orderedCuts finish cursor events) (span : Span)
    (hspan : span ∈ sweep finish cursor count events) :
    cursor ≤ span.start ∧ span.start < span.stop ∧ span.stop ≤ finish := by
  induction events generalizing cursor count with
  | nil =>
    simp only [sweep, List.mem_singleton] at hspan
    subst span
    exact ⟨Nat.le_refl _, hordered, Nat.le_refl _⟩
  | cons event events ih =>
    rcases List.mem_cons.mp hspan with hhead | htail
    · subst span
      have hlast := orderedCuts_start_lt_finish finish event.«at» events hordered.2
      exact ⟨Nat.le_refl _, hordered.1, Nat.le_of_lt hlast⟩
    · have hbounds := ih event.«at» (count + event.change) hordered.2 htail
      have hfirst := hordered.1
      exact ⟨by omega, hbounds.2⟩

/-- Half-open coverage includes the initial cut and excludes the final cut. -/
theorem sweep_coverage (finish cursor : Nat) (count : Int) (events : List Event)
    (hordered : orderedCuts finish cursor events) (position : Nat) :
    (∃ span ∈ sweep finish cursor count events, contains span position) ↔
      cursor ≤ position ∧ position < finish := by
  constructor
  · rintro ⟨span, hspan, hcontains⟩
    have hbounds := sweep_span_bounds finish cursor count events hordered span hspan
    unfold contains at hcontains
    omega
  · intro hposition
    induction events generalizing cursor count with
    | nil => exact ⟨⟨cursor, finish, count⟩, by simp [sweep], hposition⟩
    | cons event events ih =>
      by_cases hbefore : position < event.«at»
      · exact ⟨⟨cursor, event.«at», count⟩, List.mem_cons_self, hposition.1, hbefore⟩
      · have htailPosition : event.«at» ≤ position ∧ position < finish := by omega
        obtain ⟨span, hspan, hcontains⟩ :=
          ih event.«at» (count + event.change) hordered.2 htailPosition
        exact ⟨span, List.mem_cons_of_mem _ hspan, hcontains⟩

/-- No two distinct emitted spans contain the same half-open position. -/
theorem sweep_nonoverlap (finish cursor : Nat) (count : Int) (events : List Event)
    (hordered : orderedCuts finish cursor events) (left right : Span)
    (hleft : left ∈ sweep finish cursor count events)
    (hright : right ∈ sweep finish cursor count events) (position : Nat)
    (hcontainsLeft : contains left position)
    (hcontainsRight : contains right position) : left = right := by
  induction events generalizing cursor count with
  | nil =>
    simp only [sweep, List.mem_singleton] at hleft hright
    exact hleft.trans hright.symm
  | cons event events ih =>
    rcases List.mem_cons.mp hleft with hleftHead | hleftTail
    · subst left
      rcases List.mem_cons.mp hright with hrightHead | hrightTail
      · exact hrightHead.symm
      · have hbounds := sweep_span_bounds finish event.«at»
          (count + event.change) events hordered.2 right hrightTail
        unfold contains at hcontainsLeft hcontainsRight
        simp only at hcontainsLeft
        omega
    · rcases List.mem_cons.mp hright with hrightHead | hrightTail
      · subst right
        have hbounds := sweep_span_bounds finish event.«at»
          (count + event.change) events hordered.2 left hleftTail
        unfold contains at hcontainsLeft hcontainsRight
        simp only at hcontainsRight
        omega
      · exact ih event.«at» (count + event.change) hordered.2 hleftTail hrightTail

def sheetCount : Bool → Int
  | false => 0
  | true => 1

/-- Independent occlusion measurement: one contribution for each blocking sheet.
The sheet states are inputs, not values generated by the event prefix sums. -/
def blockerCount : List Bool → Int
  | [] => 0
  | sheet :: sheets => sheetCount sheet + blockerCount sheets

/-- Entering a sheet adds one; leaving subtracts one; unchanged states add zero. -/
def sheetChange : Bool → Bool → Int
  | false, true => 1
  | true, false => -1
  | _, _ => 0

/-- Sum transitions between corresponding sheets. The semantic theorems require
equal list lengths; the unmatched-list branches have no correctness claim. -/
def netChange : List Bool → List Bool → Int
  | before :: befores, after :: afters =>
    sheetChange before after + netChange befores afters
  | _, _ => 0

theorem sheetChange_eq_difference (before after : Bool) :
    sheetChange before after = sheetCount after - sheetCount before := by
  cases before <;> cases after <;> decide

theorem netChange_eq_difference (before after : List Bool)
    (hlength : before.length = after.length) :
    netChange before after = blockerCount after - blockerCount before := by
  induction before generalizing after with
  | nil =>
    cases after with
    | nil => decide
    | cons sheet sheets => simp at hlength
  | cons sheet sheets ih =>
    cases after with
    | nil => simp at hlength
    | cons next nexts =>
      have htail : sheets.length = nexts.length := by simpa using hlength
      simp only [netChange, blockerCount]
      rw [sheetChange_eq_difference, ih nexts htail]
      omega

theorem netChange_updates_count (before after : List Bool)
    (hlength : before.length = after.length) :
    blockerCount before + netChange before after = blockerCount after := by
  rw [netChange_eq_difference before after hlength]
  omega

theorem blockerCount_bounds (sheets : List Bool) :
    0 ≤ blockerCount sheets ∧ blockerCount sheets ≤ (sheets.length : Int) := by
  induction sheets with
  | nil => decide
  | cons sheet sheets ih =>
    cases sheet <;> simp only [blockerCount, sheetCount, List.length_cons] <;> omega

theorem blockerCount_zero_iff_no_blocker (sheets : List Bool) :
    blockerCount sheets = 0 ↔ true ∉ sheets := by
  induction sheets with
  | nil => simp [blockerCount]
  | cons sheet sheets ih =>
    have hnonnegative := (blockerCount_bounds sheets).1
    cases sheet <;> simp [blockerCount, sheetCount, ih] <;> omega

/-- Geometric obligations deliberately exposed as assumptions: the detector
must provide the complete interval sequence, the same sheets in matching order,
and each event's net entering/leaving change. This relation does not prove that
the Dart geometry detector supplies those states or events correctly. -/
def eventsMatchStates : List Event → List Bool → List (List Bool) → Prop
  | [], _, [] => True
  | event :: events, before, after :: afters =>
    before.length = after.length ∧
      event.change = netChange before after ∧ eventsMatchStates events after afters
  | _, _, _ => False

/-- Every emitted count equals a fresh sum over the independent sheet states
for that interval, assuming correct entering/leaving events. -/
theorem sweep_counts_match_states (finish cursor : Nat) (events : List Event)
    (before : List Bool) (afters : List (List Bool))
    (hmatch : eventsMatchStates events before afters) :
    (sweep finish cursor (blockerCount before) events).map Span.count =
      (before :: afters).map blockerCount := by
  induction events generalizing cursor before afters with
  | nil =>
    cases afters with
    | nil => rfl
    | cons after afters => contradiction
  | cons event events ih =>
    cases afters with
    | nil => contradiction
    | cons after afters =>
      obtain ⟨hlength, hchange, htail⟩ := hmatch
      have hcount : blockerCount before + event.change = blockerCount after := by
        rw [hchange]
        exact netChange_updates_count before after hlength
      simp only [sweep, List.map_cons]
      rw [hcount]
      exact congrArg (List.cons (blockerCount before)) (ih event.«at» after afters htail)

theorem sweep_counts_nonnegative_bounded (finish cursor : Nat) (events : List Event)
    (before : List Bool) (afters : List (List Bool))
    (hmatch : eventsMatchStates events before afters) (span : Span)
    (hspan : span ∈ sweep finish cursor (blockerCount before) events) :
    0 ≤ span.count ∧ span.count ≤ (before.length : Int) := by
  induction events generalizing cursor before afters with
  | nil =>
    simp only [sweep, List.mem_singleton] at hspan
    subst span
    exact blockerCount_bounds before
  | cons event events ih =>
    cases afters with
    | nil => contradiction
    | cons after afters =>
      obtain ⟨hlength, hchange, htail⟩ := hmatch
      rcases List.mem_cons.mp hspan with hhead | hrest
      · subst span
        exact blockerCount_bounds before
      · have hcount : blockerCount before + event.change = blockerCount after := by
          rw [hchange]
          exact netChange_updates_count before after hlength
        rw [hcount] at hrest
        have hbounds := ih event.«at» after afters htail hrest
        simpa [hlength] using hbounds

/-- The renderer's zero-count choice agrees interval by interval with the
absence of a blocking sheet in the supplied independent states. -/
theorem sweep_clear_flags_match_states (finish cursor : Nat) (events : List Event)
    (before : List Bool) (afters : List (List Bool))
    (hmatch : eventsMatchStates events before afters) :
    (sweep finish cursor (blockerCount before) events).map
        (fun span => decide (span.count = 0)) =
      (before :: afters).map (fun sheets => decide (true ∉ sheets)) := by
  have hcounts := congrArg (List.map (fun count : Int => decide (count = 0)))
    (sweep_counts_match_states finish cursor events before afters hmatch)
  simpa only [List.map_map, Function.comp_def, blockerCount_zero_iff_no_blocker]
    using hcounts

end InvisibleWorld.Sweep
