import Lean

open Lean

def allowedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

abbrev EnvM := StateM Environment

instance : MonadEnv EnvM where
  getEnv := get
  modifyEnv := modify

def listedTheorems (text : String) : List Name :=
  (text.splitOn "\n").filterMap fun line =>
    match ((line.replace "\r" "").splitOn " ").filter (· ≠ "") with
    | ["#print", "axioms", n] => some n.toName
    | _ => none

def main : IO UInt32 := do
  let targets := listedTheorems (← IO.FS.readFile "AxiomCheck.lean")
  if targets.isEmpty then
    IO.eprintln "No `#print axioms` targets found in AxiomCheck.lean."
    return 1
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `Aegis }] {} 0
  let mut failed := false
  for n in targets do
    if !env.contains n then
      IO.eprintln s!"{n}: not found in the `Aegis` environment"
      failed := true
      continue
    let used := ((collectAxioms n : EnvM (Array Name)).run' env).toList
    let bad := used.filter (fun a => !allowedAxioms.contains a)
    IO.println s!"'{n}' depends on axioms: {used}"
    if !bad.isEmpty then
      IO.eprintln s!"{n}: non-standard axioms {bad}"
      failed := true
  if failed then
    IO.eprintln "Gate G2 axiom check FAILED for aegis."
    return 1
  IO.println "Gate G2 axiom check passed for aegis."
  return 0
