import Lean

open Lean Elab Command

/-- Audit all public theorems in the proof/model and generated-case namespaces.
The allowlist is Lean's three standard logical axioms, not project assumptions. -/
elab "#audit_qi_proofs" : command => do
  let env ← getEnv
  let allowed : Array Name := #[`propext, `Quot.sound, `Classical.choice]
  let mut checked : Nat := 0
  let mut used : Array Name := #[]
  for (name, info) in env.constants.toList do
    if (`InvisibleWorld).isPrefixOf name && info.isTheorem then
      let axioms ← collectAxioms name
      for axiomName in axioms do
        unless allowed.contains axiomName do
          throwError "Unapproved axiom {axiomName} in {name}"
        unless used.contains axiomName do
          used := used.push axiomName
      checked := checked + 1
  if checked == 0 then
    throwError "No InvisibleWorld theorems were checked"
  logInfo m!"QI axiom audit: {checked} theorems; dependencies {used}"
