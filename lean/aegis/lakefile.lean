import Lake
open Lake DSL

package «aegis»

@[default_target]
lean_lib Aegis

@[default_target]
lean_exe axioms where
  root := `Axioms
  supportInterpreter := true

@[default_target]
lean_exe «export-vectors» where
  root := `ExportVectors
