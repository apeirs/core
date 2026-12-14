import Lake
open Lake DSL

package «verification-study»

@[default_target]
lean_lib Study

@[default_target]
lean_exe axioms where
  root := `Axioms

@[default_target]
lean_exe «export-vectors» where
  root := `ExportVectors
