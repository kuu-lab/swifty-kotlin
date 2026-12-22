import Init.Data.List.Find
import Init.Omega

/-! Package boundaries and JDK import selection used by JVM classpath extraction. -/

namespace ParserProofs.JVMJDKPackageBoundary

def packagePrefixLength (uppercase : List Bool) : Nat :=
  match uppercase.dropLast with
  | _ :: _ :: candidates => 2 + candidates.findIdx id
  | _ => 0

theorem fewerThanThreeComponents (uppercase : List Bool) (h : uppercase.length < 3) :
    packagePrefixLength uppercase = 0 := by
  match uppercase with
  | [] | [_] | [_, _] => rfl
  | _ :: _ :: _ :: _ =>
    simp only [List.length_cons] at h
    omega

theorem scanningTheTerminalCannotChangeTheBoundary (first second terminal : Bool)
    (middle : List Bool) :
    packagePrefixLength ((first :: second :: middle) ++ [terminal]) =
      2 + min ((middle ++ [terminal]).findIdx id) middle.length := by
  have terminalDrop : [terminal].dropLast = [] := rfl
  simp only [packagePrefixLength, List.dropLast_append_of_ne_nil (by simp : [terminal] ≠ []),
    terminalDrop, List.append_nil, List.findIdx_append]
  have middleBound := List.findIdx_le_length (p := id) (xs := middle)
  split <;> omega

end ParserProofs.JVMJDKPackageBoundary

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
