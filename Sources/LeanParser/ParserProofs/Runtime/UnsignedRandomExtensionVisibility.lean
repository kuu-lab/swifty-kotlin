namespace ParserProofs.Runtime.UnsignedRandomExtensionVisibility

structure ScanInput where
  -- Rows are two package names, an optional member, an optional alias, and the wildcard flag.
  -- Name IDs are shifted by one so that zero can represent absence.
  imports : Array UInt64
  filePackageFirst : UInt64
  filePackageSecond : UInt64
  packageFirst : UInt64
  packageSecond : UInt64
  pathMember : UInt64
  declarationName : UInt64
  calleeName : UInt64

structure ScanResult where
  visible : Bool

private def matchesImport (input : ScanInput) (offset : Nat) : Bool :=
  let member := input.imports[offset + 2]!
  let aliasName := input.imports[offset + 3]!
  let wildcard := input.imports[offset + 4]! != 0
  let importedName := if aliasName == 0 then input.declarationName else aliasName
  input.imports[offset]! == input.packageFirst &&
    input.imports[offset + 1]! == input.packageSecond &&
    -- Older frontend caches can contain a package import without the wildcard flag.
    ((member == 0 && aliasName == 0) ||
      (!wildcard && member == input.pathMember && importedName == input.calleeName))

private def hasMatchingImport (input : ScanInput) (offset : Nat) : Nat → Bool
  | 0 => false
  | count + 1 => matchesImport input offset || hasMatchingImport input (offset + 5) count

-- @describe word
def run (input : ScanInput) : ScanResult :=
  if input.filePackageFirst == input.packageFirst && input.filePackageSecond == input.packageSecond then
    ⟨true⟩
  else
    ⟨hasMatchingImport input 0 (input.imports.size / 5)⟩

theorem visibleInSamePackage (input : ScanInput)
    (first : input.filePackageFirst = input.packageFirst)
    (second : input.filePackageSecond = input.packageSecond) : (run input).visible = true := by
  simp [run, first, second]

private def withImports (imports : Array UInt64) (calleeName : UInt64 := 3) : ScanInput :=
  ⟨imports, 0, 0, 1, 2, 3, 3, calleeName⟩

example : (run (withImports #[])).visible = false := by decide
example : (run (withImports #[1, 2, 3, 0, 0])).visible = true := by decide
example : (run (withImports #[1, 2, 3, 4, 0] 4)).visible = true := by decide
example : (run (withImports #[1, 2, 3, 4, 0])).visible = false := by decide
example : (run (withImports #[1, 2, 0, 0, 1])).visible = true := by decide
example : (run (withImports #[1, 2, 0, 0, 0])).visible = true := by decide
example : (run (withImports #[1, 2, 0, 4, 1] 4)).visible = false := by decide
example : (run (withImports #[1, 2, 3, 0, 1])).visible = false := by decide
example : (run (withImports #[1, 4, 3, 0, 0, 1, 2, 3, 0, 0])).visible = true := by decide

end ParserProofs.Runtime.UnsignedRandomExtensionVisibility
