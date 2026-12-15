import Lean

open Lean

-- This file is elaborated independently of the pilot modules. Inspect compiled
-- declarations rather than relying on diagnostics emitted by the proof source.
def audit (specs : List String) : CoreM Unit := do
  let env ← getEnv
  for spec in specs do
    let [kind, decl] := spec.splitOn ":" | throwError "bad axiom spec {spec}"
    let expected : List Name ← match kind with
      | "std" => pure [`propext, `Classical.choice, `Quot.sound]
      | "quot" => pure [`propext, `Quot.sound]
      | "prop" => pure [`propext]
      | "none" => pure []
      | _ => throwError "unknown axiom profile {kind}"
    let n := decl.toName
    let some (.thmInfo _) := env.find? n | throwError "missing theorem {n}"
    let actual ← collectAxioms n
    unless actual.size == expected.length && expected.all (fun ax => actual.contains ax) do
      throwError "unexpected axioms for {n}: {actual}, expected {expected}"
    IO.println s!"Checked {n} {actual}"

def main (args : List String) : IO Unit := do
  let mod :: specs := args | throw <| IO.userError "expected module and theorem specs"
  if specs.isEmpty then throw <| IO.userError "empty audit"
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := mod.toName }] {}
  (audit specs).toIO' {fileName := "<audit>", fileMap := default} {env}
