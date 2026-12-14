import Study

-- Fail if even one named declaration has no readable report.
def allowedReport (name line : String) : Bool :=
  let marker := "'" ++ name ++ "' depends on axioms: ["
  if line == "'" ++ name ++ "' does not depend on any axioms" then true
  else if line.startsWith marker && line.endsWith "]" then
    let names := ((line.splitOn marker)[1]!.splitOn "]")[0]!.splitOn ", "
    names.all fun n => ["propext", "Classical.choice", "Quot.sound"].contains n
  else false

def main : IO Unit := do
  let source ← IO.FS.readFile "AxiomCheck.lean"
  let names := (source.splitOn "\n").filterMap fun line =>
    match line.splitOn " " with
    | ["#print", "axioms", name] => some name
    | _ => none
  unless names.length == 28 && names.eraseDups.length == names.length do
    throw <| IO.userError "Expected 28 distinct study declarations"
  let out ← IO.Process.output { cmd := "lake", args := #["env", "lean", "AxiomCheck.lean"] }
  IO.print out.stdout
  IO.eprint out.stderr
  unless out.exitCode == 0 do throw <| IO.userError "Study did not elaborate"
  let reports := (out.stdout.splitOn "\n").filter (fun l => l.startsWith "'")
  unless reports.length == names.length && (names.zip reports).all (fun p => allowedReport p.1 p.2) do
    throw <| IO.userError "Missing, unexpected or disallowed study axiom report"
