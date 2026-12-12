namespace ParserProofs.JVMJDKImportSelection

structure Selection where
  usesKotlinPath : Bool
  recursiveImport : Bool
  includeConcurrentParent : Bool
  deriving DecidableEq

def usesKotlinPath (path : String) : Bool :=
  path == "kotlin.io.path" || path.startsWith "kotlin.io.path." || path == "kotlin.io.Path"

def select (path packagePath : String) : Selection :=
  if usesKotlinPath path then
    ⟨true, false, false⟩
  else
    let concurrent := packagePath == "java/util/concurrent"
    ⟨false, concurrent || packagePath == "java/time" || packagePath == "java/nio", concurrent⟩

theorem kotlin_path_skips_imported_package (path packagePath : String)
    (isPath : usesKotlinPath path = true) :
    select path packagePath = ⟨true, false, false⟩ := by
  simp [select, isPath]

theorem concurrent_parent_requires_recursive_import (path packagePath : String)
    (includesParent : (select path packagePath).includeConcurrentParent = true) :
    (select path packagePath).recursiveImport = true := by
  by_cases isPath : usesKotlinPath path = true
  · simp [select, isPath] at includesParent
  · simp [select, isPath] at includesParent ⊢
    simp [includesParent]

end ParserProofs.JVMJDKImportSelection
