import Init
import Init.Omega
import Std
import Std.Data.HashSet
import ParserProofs.GeneratedEnumCodes

-- KUU-4859: the boxing/unboxing necessity decision. Whether a value must be
-- unboxed (or boxed for copy) at the ABI boundary is decided from the source
-- and target type classifications; the proofs pin the existing exceptions —
-- nullable primitives, Any, the String aggregate, and the double/float
-- sentinel exclusion — over the finite case space.

namespace ParserProofs

open ParserProofs.GeneratedEnumCodes

/-- Primitive type ids, mirroring the compiler's PrimitiveType ordering.
    15 encodes "not a primitive". -/
def primBoolean : Nat := primitiveTypeBoolean
def primChar : Nat := primitiveTypeChar
def primInt : Nat := primitiveTypeInt
def primLong : Nat := primitiveTypeLong
def primFloat : Nat := primitiveTypeFloat
def primDouble : Nat := primitiveTypeDouble

/-- Source type categories. -/
def catAnyOrNullableAny : Nat := 0
def catNonValueClassReference : Nat := 1
def catTypeParam : Nat := 2
def catPrimitiveNullable : Nat := 3
def catPrimitiveNonNull : Nat := 4
def catOther : Nat := 5

/-- The decision input: source classification plus the target shape. -/
structure BoxInput where
  sourceCategory : Nat
  sourcePrimitive : Nat
  targetIsPrimitiveNonNull : Bool
  targetPrimitive : Nat
  targetIsPrimitiveNullable : Bool
  targetIsNonNullStringStruct : Bool
  deriving DecidableEq

/-- Unboxing decision, mirroring the production rules:
    - Any / nullable Any unboxes to non-null primitives and the String aggregate
    - non-value-class references and type parameters unbox to non-null primitives
    - nullable primitives unbox to the same non-null primitive
    - non-null primitives unbox to the same non-null primitive EXCEPT double
      and float, whose bit patterns collide with the null sentinel -/
def needsUnboxing (input : BoxInput) : Bool :=
  if input.sourceCategory == catAnyOrNullableAny then
    input.targetIsPrimitiveNonNull || input.targetIsNonNullStringStruct
  else if input.sourceCategory == catNonValueClassReference then
    input.targetIsPrimitiveNonNull
  else if input.sourceCategory == catTypeParam then
    input.targetIsPrimitiveNonNull
  else if input.sourceCategory == catPrimitiveNullable then
    input.targetIsPrimitiveNonNull && input.targetPrimitive == input.sourcePrimitive
  else if input.sourceCategory == catPrimitiveNonNull then
    input.targetIsPrimitiveNonNull && input.targetPrimitive == input.sourcePrimitive
      && input.sourcePrimitive != primFloat && input.sourcePrimitive != primDouble
  else
    false

/-- Boxing-for-copy decision: a non-null primitive copied into the same
    nullable primitive boxes. -/
def needsBoxingForCopy (input : BoxInput) : Bool :=
  input.sourceCategory == catPrimitiveNonNull
    && input.targetIsPrimitiveNullable
    && input.targetPrimitive == input.sourcePrimitive

def mkInput (cat sp : Nat) (tnp tp : Nat) (tnpl ss : Bool) : BoxInput :=
  ⟨cat, sp, tnp == 1, tp, tnpl, ss⟩

/- The finite exception cases. -/

/-- Double does not unbox non-null to non-null: the null-sentinel collision. -/
theorem double_nonnull_never_unboxes :
    needsUnboxing (mkInput catPrimitiveNonNull primDouble 1 primDouble false false) = false := rfl

/-- Float does not unbox non-null to non-null either. -/
theorem float_nonnull_never_unboxes :
    needsUnboxing (mkInput catPrimitiveNonNull primFloat 1 primFloat false false) = false := rfl

/-- Boolean, char, int and long DO unbox non-null to non-null — the sentinel
    cannot collide with a valid value for these. -/
theorem safe_primitives_unbox :
    needsUnboxing (mkInput catPrimitiveNonNull primBoolean 1 primBoolean false false) = true
    ∧ needsUnboxing (mkInput catPrimitiveNonNull primChar 1 primChar false false) = true
    ∧ needsUnboxing (mkInput catPrimitiveNonNull primInt 1 primInt false false) = true
    ∧ needsUnboxing (mkInput catPrimitiveNonNull primLong 1 primLong false false) = true := by
  simp [needsUnboxing, mkInput, catPrimitiveNonNull, primBoolean, primChar, primInt, primLong, primFloat, primDouble,
    primitiveTypeBoolean, primitiveTypeChar, primitiveTypeInt, primitiveTypeLong, primitiveTypeFloat, primitiveTypeDouble]

/-- The exception is exactly double/float: every other small primitive id
    unboxes. Proved over the finite list of the remaining primitives in one
    decision. -/
theorem only_float_double_excepted :
    (List.range 6).all fun p =>
      (p == primFloat || p == primDouble)
        || needsUnboxing (mkInput catPrimitiveNonNull p 1 p false false) := by
  decide

/-- Nullable primitive unboxes to the same non-null primitive. -/
theorem nullable_primitive_unboxes (p : Nat) :
    needsUnboxing (mkInput catPrimitiveNullable p 1 p false false) = true := by
  simp [needsUnboxing, mkInput, catPrimitiveNullable, catAnyOrNullableAny, catNonValueClassReference, catTypeParam]

/-- Any unboxes to the String aggregate even when the target is not a
    primitive — the existing string exception. -/
theorem any_unboxes_to_string_aggregate :
    needsUnboxing (mkInput catAnyOrNullableAny 15 0 15 false true) = true := rfl

/-- Any does not unbox to a reference target. -/
theorem any_never_unboxes_to_reference :
    needsUnboxing (mkInput catAnyOrNullableAny 15 0 15 false false) = false := rfl

/-- Any unboxes to non-null primitives. -/
theorem any_unboxes_to_primitive :
    needsUnboxing (mkInput catAnyOrNullableAny 15 1 primInt false false) = true := rfl

/-- Non-value-class references unbox only to non-null primitives. -/
theorem reference_unbox_shape :
    needsUnboxing (mkInput catNonValueClassReference 15 1 primLong false false) = true
    ∧ needsUnboxing (mkInput catNonValueClassReference 15 0 15 false true) = false := by
  simp [needsUnboxing, mkInput, catNonValueClassReference, catAnyOrNullableAny]

/-- Mismatched primitives never unbox: a nullable int does not unbox to long. -/
theorem mismatched_primitives_never_unbox :
    needsUnboxing (mkInput catPrimitiveNullable primInt 1 primLong false false) = false := rfl

/-- Boxing for copy fires exactly for non-null primitive into same nullable. -/
theorem boxing_for_copy_cases :
    needsBoxingForCopy (mkInput catPrimitiveNonNull primInt 0 primInt true false) = true
    ∧ needsBoxingForCopy (mkInput catPrimitiveNullable primInt 0 primInt true false) = false
    ∧ needsBoxingForCopy (mkInput catPrimitiveNonNull primInt 0 primLong true false) = false := by
  simp [needsBoxingForCopy, mkInput, catPrimitiveNonNull, catPrimitiveNullable, primInt, primLong,
    primitiveTypeInt, primitiveTypeLong]

/-- Other categories never unbox. -/
theorem other_category_never_unboxes (tp : Nat) (ss : Bool) :
    needsUnboxing (mkInput catOther 15 1 tp false ss) = false := rfl

end ParserProofs

set_option warningAsError true

namespace ParserProofs.BundledPredeclare

abbrev Text := List UInt8

structure BasenameNominal where
  basename : Text
  nominal : Text
  deriving Repr, DecidableEq

structure Row where
  packageFQName : List Text
  kind : Nat
  names : List Text
  paths : List Text
  basenameNominals : List BasenameNominal
  bundledStdlibOnly : Bool
  skipFileIfDefined : List Text
  skipSweepIfDefined : List Text
  shells : List Text
  firstShellTypeParameter : Option Text
  deriving Repr, DecidableEq

structure NominalDecl where
  kind : Nat
  name : Text
  deriving Repr, DecidableEq

structure SourceFile where
  packageFQName : List Text
  path : Text
  isBundledStdlib : Bool
  hasFileScope : Bool
  decls : List NominalDecl
  deriving Repr, DecidableEq

structure FileAction where
  fileIndex : Nat
  ownerKind : Nat
  targets : List Text
  deriving Repr, DecidableEq

structure ShellAction where
  shellIndex : Nat
  hasTypeParameter : Bool
  deriving Repr, DecidableEq

structure BasenameNominalInternAction where
  fileIndex : Nat
  basenameNominalIndex : Nat
  deriving Repr, DecidableEq

structure RowPlan where
  hasSkipSweepQuery : Bool
  basenameNominalInternActions : List BasenameNominalInternAction
  fileActions : List FileAction
  shellActions : List ShellAction
  deriving Repr, DecidableEq

def rowKindClassOnly := 0
def rowKindInterfaceOnly := 1
def rowKindClassOrInterface := 2
def rowKindAny := 3

def declKindClass := 0
def declKindInterface := 1
def declKindObject := 2
def declKindTypeAlias := 3

def ownerNone := 0
def ownerSkipFile := 1
def ownerBasenameNominal := 2

def slashByte : UInt8 := 47

def utf8 (text : String) : Text := text.toUTF8.data.toList

def containsText (values : List Text) (needle : Text) : Bool :=
  values.any fun value => value == needle

def lastPathComponentLoop : Text → Text → Text → Text
  | [], currentRev, bestRev =>
      (if currentRev.isEmpty then bestRev else currentRev).reverse
  | byte :: rest, currentRev, bestRev =>
      if byte == slashByte then
        lastPathComponentLoop rest [] (if currentRev.isEmpty then bestRev else currentRev)
      else
        lastPathComponentLoop rest (byte :: currentRev) bestRev

def lastPathComponent (path : Text) : Text :=
  lastPathComponentLoop path [] []

def lookupBasenameNominal : List BasenameNominal → Text → Option Text
  | [], _ => none
  | entry :: rest, basename =>
      if entry.basename == basename then
        some entry.nominal
      else
        lookupBasenameNominal rest basename

def baseOwnerKind (row : Row) : Nat :=
  if row.skipFileIfDefined.isEmpty then ownerNone else ownerSkipFile

structure TargetSelection where
  targets : List Text
  ownerKind : Nat
  deriving Repr, DecidableEq

def selectTargets (row : Row) (file : SourceFile) : Option TargetSelection :=
  if row.paths.isEmpty && row.basenameNominals.isEmpty then
    some ⟨row.names, baseOwnerKind row⟩
  else if !(row.paths.isEmpty || containsText row.paths file.path) then
    none
  else if row.basenameNominals.isEmpty then
    some ⟨row.names, baseOwnerKind row⟩
  else do
    let nominal ← lookupBasenameNominal row.basenameNominals (lastPathComponent file.path)
    some ⟨[nominal], ownerBasenameNominal⟩

def declKindSelected (rowKind declKind : Nat) : Bool :=
  if rowKind == rowKindClassOnly then
    declKind == declKindClass
  else if rowKind == rowKindInterfaceOnly then
    declKind == declKindInterface
  else if rowKind == rowKindClassOrInterface then
    declKind == declKindClass || declKind == declKindInterface
  else
    declKind == declKindClass || declKind == declKindInterface ||
      declKind == declKindObject || declKind == declKindTypeAlias

def targetsCovered (row : Row) (file : SourceFile) (targets : List Text) : Bool :=
  targets.isEmpty || file.decls.any fun decl =>
    declKindSelected row.kind decl.kind && containsText targets decl.name

def fileAction (row : Row) (file : SourceFile) (fileIndex : Nat) : Option FileAction :=
  if (row.packageFQName.isEmpty || row.packageFQName == file.packageFQName) &&
      (!row.bundledStdlibOnly || file.isBundledStdlib) && file.hasFileScope then do
      let selection ← selectTargets row file
      if targetsCovered row file selection.targets then
        some ⟨fileIndex, selection.ownerKind, selection.targets⟩
      else
        none
  else
    none

def fileActionsFrom (row : Row) : List SourceFile → Nat → List FileAction
  | [], _ => []
  | file :: rest, index =>
      let tail := fileActionsFrom row rest (index + 1)
      match fileAction row file index with
      | some action => action :: tail
      | none => tail

def fileActions (row : Row) (files : List SourceFile) : List FileAction :=
  fileActionsFrom row files 0

def findBasenameNominalIndexFrom : List BasenameNominal → Text → Nat → Option Nat
  | [], _, _ => none
  | entry :: rest, basename, index =>
      if entry.basename == basename then some index
      else findBasenameNominalIndexFrom rest basename (index + 1)

def basenameNominalInternAction (row : Row) (file : SourceFile) (fileIndex : Nat) : Option BasenameNominalInternAction :=
  if (row.packageFQName.isEmpty || row.packageFQName == file.packageFQName) &&
      (!row.bundledStdlibOnly || file.isBundledStdlib) &&
      !(row.paths.isEmpty && row.basenameNominals.isEmpty) &&
      (row.paths.isEmpty || containsText row.paths file.path) &&
      !row.basenameNominals.isEmpty then
    let basename := lastPathComponent file.path
    do
      let index ← findBasenameNominalIndexFrom row.basenameNominals basename 0
      some ⟨fileIndex, index⟩
  else
    none

def basenameNominalInternActionsFrom (row : Row) : List SourceFile → Nat → List BasenameNominalInternAction
  | [], _ => []
  | file :: rest, index =>
      let tail := basenameNominalInternActionsFrom row rest (index + 1)
      match basenameNominalInternAction row file index with
      | some action => action :: tail
      | none => tail

def basenameNominalInternActions (row : Row) (files : List SourceFile) : List BasenameNominalInternAction :=
  basenameNominalInternActionsFrom row files 0

def shellActionsFrom (firstTypeParameter : Option Text) : List Text → Nat → List ShellAction
  | [], _ => []
  | _ :: rest, index =>
      let hasTypeParameter :=
        match firstTypeParameter with
        | some _ => index == 0
        | none => false
      ⟨index, hasTypeParameter⟩ :: shellActionsFrom firstTypeParameter rest (index + 1)

def shellActions (row : Row) : List ShellAction :=
  shellActionsFrom row.firstShellTypeParameter row.shells 0

def planRow (row : Row) (files : List SourceFile) : RowPlan :=
  ⟨!row.skipSweepIfDefined.isEmpty, basenameNominalInternActions row files, fileActions row files, shellActions row⟩

def plan (rows : List Row) (files : List SourceFile) : List RowPlan :=
  rows.map fun row => planRow row files

def basenameNominalIndexPlusOneFrom : List BasenameNominal → Text → Nat → Nat
  | [], _, _ => 0
  | entry :: rest, nominal, index =>
      if entry.nominal == nominal then
        index + 1
      else
        basenameNominalIndexPlusOneFrom rest nominal (index + 1)

def basenameNominalIndexPlusOne (row : Row) (action : FileAction) : Nat :=
  if action.ownerKind == ownerBasenameNominal then
    match action.targets with
    | [nominal] => basenameNominalIndexPlusOneFrom row.basenameNominals nominal 0
    | _ => 0
  else
    0

def encodeFileAction (row : Row) (action : FileAction) : List Nat :=
  [action.fileIndex, action.ownerKind, basenameNominalIndexPlusOne row action]

def encodeShellAction (action : ShellAction) : List Nat :=
  [action.shellIndex, if action.hasTypeParameter then 1 else 0]

def encodeRowPlan (row : Row) (rowPlan : RowPlan) : List Nat :=
  [if rowPlan.hasSkipSweepQuery then 1 else 0, rowPlan.fileActions.length, rowPlan.shellActions.length,
    rowPlan.basenameNominalInternActions.length] ++
    (rowPlan.basenameNominalInternActions.flatMap fun action => [action.fileIndex, action.basenameNominalIndex + 1]) ++
    (rowPlan.fileActions.flatMap fun action => encodeFileAction row action) ++
    (rowPlan.shellActions.flatMap encodeShellAction)

def encodePlanRows : List Row → List RowPlan → List Nat
  | [], [] => []
  | row :: rows, rowPlan :: rowPlans =>
      encodeRowPlan row rowPlan ++ encodePlanRows rows rowPlans
  | _, _ => []

def encodePlan (rows : List Row) (plans : List RowPlan) : List Nat :=
  [1, plans.length] ++ encodePlanRows rows plans

def baseRow : Row :=
  ⟨[], rowKindAny, [], [], [], false, [], [], [], none⟩

def baseFile : SourceFile :=
  ⟨[], [], false, true, []⟩

def classDecl (name : String) : NominalDecl := ⟨declKindClass, utf8 name⟩
def interfaceDecl (name : String) : NominalDecl := ⟨declKindInterface, utf8 name⟩
def objectDecl (name : String) : NominalDecl := ⟨declKindObject, utf8 name⟩
def typeAliasDecl (name : String) : NominalDecl := ⟨declKindTypeAlias, utf8 name⟩

theorem row_order_then_file_order_is_preserved_instance :
    plan [
      { baseRow with names := [utf8 "A", utf8 "B"] },
      { baseRow with names := [utf8 "B"] }
    ] [
      { baseFile with decls := [classDecl "A"] },
      { baseFile with decls := [classDecl "B"] }
    ] = [
      ⟨false, [], [
        ⟨0, ownerNone, [utf8 "A", utf8 "B"]⟩,
        ⟨1, ownerNone, [utf8 "A", utf8 "B"]⟩
      ], []⟩,
      ⟨false, [], [⟨1, ownerNone, [utf8 "B"]⟩], []⟩
    ] := by
  decide

theorem package_and_declaration_kind_filter_instance :
    plan [
      { baseRow with
        packageFQName := [utf8 "kotlin"]
        kind := rowKindClassOrInterface
        names := [utf8 "Type"] }
    ] [
      { baseFile with packageFQName := [utf8 "kotlin"], decls := [classDecl "Type"] },
      { baseFile with packageFQName := [utf8 "other"], decls := [classDecl "Type"] },
      { baseFile with packageFQName := [utf8 "kotlin"], decls := [objectDecl "Type"] },
      { baseFile with packageFQName := [utf8 "kotlin"], decls := [interfaceDecl "Type"] },
      { baseFile with packageFQName := [utf8 "kotlin"], decls := [typeAliasDecl "Type"] }
    ] = [
      ⟨false, [], [
        ⟨0, ownerNone, [utf8 "Type"]⟩,
        ⟨3, ownerNone, [utf8 "Type"]⟩
      ], []⟩
    ] := by
  decide

theorem any_kind_includes_objects_and_typealiases_instance :
    plan [
      { baseRow with names := [utf8 "Type"] }
    ] [
      { baseFile with decls := [objectDecl "Type"] },
      { baseFile with decls := [typeAliasDecl "Type"] }
    ] = [
      ⟨false, [], [
        ⟨0, ownerNone, [utf8 "Type"]⟩,
        ⟨1, ownerNone, [utf8 "Type"]⟩
      ], []⟩
    ] := by
  decide

theorem basename_nominal_uses_last_nonempty_path_component_instance :
    lastPathComponent (utf8 "__bundled_kotlin/collections/Set.kt") = utf8 "Set.kt" ∧
    lastPathComponent (utf8 "__bundled_kotlin/collections/Set.kt/") = utf8 "Set.kt" ∧
    lastPathComponent (utf8 "__bundled_kotlin//Set.kt") = utf8 "Set.kt" := by
  decide

theorem path_basename_bundled_and_owner_override_instance :
    plan [
      { baseRow with
        packageFQName := [utf8 "kotlin", utf8 "collections"]
        kind := rowKindClassOrInterface
        paths := [utf8 "__bundled_kotlin/collections/Set.kt"]
        basenameNominals := [⟨utf8 "Set.kt", utf8 "Set"⟩]
        bundledStdlibOnly := true }
    ] [
      { baseFile with
        packageFQName := [utf8 "kotlin", utf8 "collections"]
        path := utf8 "__bundled_kotlin/collections/Set.kt"
        isBundledStdlib := true
        decls := [interfaceDecl "Set"] },
      { baseFile with
        packageFQName := [utf8 "kotlin", utf8 "collections"]
        path := utf8 "__bundled_kotlin/collections/Set.kt"
        isBundledStdlib := false
        decls := [interfaceDecl "Set"] },
      { baseFile with
        packageFQName := [utf8 "kotlin", utf8 "collections"]
        path := utf8 "__bundled_kotlin/collections/Map.kt"
        isBundledStdlib := true
        decls := [interfaceDecl "Set"] },
      { baseFile with
        packageFQName := [utf8 "kotlin", utf8 "collections"]
        path := utf8 "__bundled_kotlin/collections/Set.kt"
        isBundledStdlib := true
        decls := [interfaceDecl "Other"] }
    ] = [
      ⟨false, [⟨0, 0⟩, ⟨3, 0⟩], [⟨0, ownerBasenameNominal, [utf8 "Set"]⟩], []⟩
    ] := by
  decide

theorem empty_targets_match_path_rows_and_file_scope_is_required_instance :
    plan [
      { baseRow with paths := [utf8 "__bundled_java/util/Locale.kt"] }
    ] [
      { baseFile with path := utf8 "__bundled_java/util/Locale.kt" },
      { baseFile with path := utf8 "__bundled_java/util/Locale.kt", hasFileScope := false },
      { baseFile with path := utf8 "user/Locale.kt" }
    ] = [
      ⟨false, [], [⟨0, ownerNone, []⟩], []⟩
    ] := by
  decide

theorem basename_intern_happens_after_path_match_before_scope_and_declaration_filters_instance :
    plan [
      { baseRow with
        kind := rowKindInterfaceOnly
        paths := [utf8 "stdlib/Set.kt"]
        basenameNominals := [⟨utf8 "Set.kt", utf8 "Set"⟩] }
    ] [
      { baseFile with path := utf8 "stdlib/Set.kt", hasFileScope := false },
      { baseFile with path := utf8 "stdlib/Set.kt", decls := [classDecl "Set"] },
      { baseFile with path := utf8 "stdlib/Other.kt", decls := [interfaceDecl "Set"] }
    ] = [
      ⟨false, [⟨0, 0⟩, ⟨1, 0⟩], [], []⟩
    ] := by
  decide

theorem skip_queries_keep_their_distinct_positions_instance :
    plan [
      { baseRow with
        names := [utf8 "Comparator"]
        skipFileIfDefined := [utf8 "kotlin", utf8 "Comparator"] },
      { baseRow with
        basenameNominals := [⟨utf8 "Set.kt", utf8 "Set"⟩]
        skipSweepIfDefined := [utf8 "java", utf8 "util", utf8 "Locale"] }
    ] [
      { baseFile with decls := [classDecl "Comparator"] },
      { baseFile with path := utf8 "any/Set.kt", decls := [classDecl "Set"] }
    ] = [
      ⟨false, [], [⟨0, ownerSkipFile, [utf8 "Comparator"]⟩], []⟩,
      ⟨true, [⟨1, 0⟩], [⟨1, ownerBasenameNominal, [utf8 "Set"]⟩], []⟩
    ] := by
  decide

theorem shell_order_is_preserved_and_type_parameter_is_first_only_instance :
    shellActions { baseRow with
      shells := [utf8 "Array", utf8 "IntArray", utf8 "UIntArray"]
      firstShellTypeParameter := some (utf8 "T") } = [
      ⟨0, true⟩, ⟨1, false⟩, ⟨2, false⟩
    ] := by
  decide

theorem shells_are_planned_even_when_sweep_has_a_skip_query_instance :
    plan [
      { baseRow with
        skipSweepIfDefined := [utf8 "java", utf8 "util", utf8 "Locale"]
        shells := [utf8 "Locale"] }
    ] [] = [
      ⟨true, [], [], [⟨0, false⟩]⟩
    ] := by
  decide

end ParserProofs.BundledPredeclare

set_option warningAsError true

namespace ParserProofs.BundledStdlibPackageSelection

abbrev NameId := UInt64
abbrev NamePath := List NameId

structure CandidateFact where
  hasSymbol : Bool
  package : NamePath
  deriving Repr, DecidableEq

structure ImportFact where
  path : NamePath
  receiverMatches : Bool
  deriving Repr, DecidableEq

structure PlanInput where
  sourcePackage : NamePath
  candidates : List CandidateFact
  imports : List ImportFact
  deriving Repr, DecidableEq

inductive Selection where
  | none
  | sourcePackage
  | directImport (index : Nat)
  | parentImport (index : Nat)
  deriving Repr, DecidableEq

def candidatePackage (candidate : CandidateFact) : Option NamePath :=
  if candidate.hasSymbol && candidate.package.length > 0 then
    some candidate.package
  else
    none

def validPackages (candidates : List CandidateFact) : List NamePath :=
  candidates.filterMap candidatePackage

private def selectImportWithSet (packages : Std.HashSet NamePath) : List ImportFact → Nat → Selection
  | [], _ => .none
  | fact :: rest, index =>
    if packages.contains fact.path then
      .directImport index
    else
      let parentPackage := fact.path.dropLast
      if fact.path.length > 1 && packages.contains parentPackage && fact.receiverMatches then
        .parentImport index
      else
        selectImportWithSet packages rest (index + 1)

def selectImport (packages : List NamePath) (imports : List ImportFact) (index : Nat) : Selection :=
  selectImportWithSet (Std.HashSet.ofList packages) imports index

def choose (input : PlanInput) : Selection :=
  let packages := validPackages input.candidates
  if packages.isEmpty then
    .none
  else
    let packageSet := Std.HashSet.ofList packages
    if packageSet.contains input.sourcePackage then
      .sourcePackage
    else
      selectImportWithSet packageSet input.imports 0

private def pkgA : NamePath := [1, 10]
private def pkgB : NamePath := [2, 20]
private def aliasInA : NamePath := [1, 10, 100]
private def aliasInB : NamePath := [2, 20, 100]

theorem empty_candidates_have_no_selection :
    choose {
      sourcePackage := pkgA
      candidates := []
      imports := [{ path := pkgA, receiverMatches := true }]
    } = .none := by
  decide

theorem missing_symbols_and_empty_packages_are_invalid :
    choose {
      sourcePackage := pkgA
      candidates := [
        { hasSymbol := false, package := pkgA },
        { hasSymbol := true, package := [] }
      ]
      imports := [{ path := pkgA, receiverMatches := true }]
    } = .none := by
  decide

theorem current_package_wins_before_imports :
    choose {
      sourcePackage := pkgA
      candidates := [
        { hasSymbol := true, package := pkgB },
        { hasSymbol := true, package := pkgA }
      ]
      imports := [
        { path := pkgB, receiverMatches := false },
        { path := aliasInB, receiverMatches := true }
      ]
    } = .sourcePackage := by
  simp [choose, validPackages, candidatePackage, pkgA, pkgB]

theorem direct_import_wins_before_receiver_parent_for_same_import :
    choose {
      sourcePackage := [9]
      candidates := [
        { hasSymbol := true, package := pkgA },
        { hasSymbol := true, package := aliasInA }
      ]
      imports := [{ path := aliasInA, receiverMatches := true }]
    } = .directImport 0 := by
  simp [choose, validPackages, candidatePackage, selectImportWithSet, pkgA, aliasInA]

theorem imports_are_inspected_in_source_order :
    choose {
      sourcePackage := [9]
      candidates := [
        { hasSymbol := true, package := pkgA },
        { hasSymbol := true, package := pkgB }
      ]
      imports := [
        { path := aliasInA, receiverMatches := true },
        { path := pkgB, receiverMatches := false }
      ]
    } = .parentImport 0 := by
  simp [choose, validPackages, candidatePackage, selectImportWithSet, pkgA, pkgB, aliasInA]

theorem direct_import_in_source_order_wins :
    choose {
      sourcePackage := [9]
      candidates := [
        { hasSymbol := true, package := pkgA },
        { hasSymbol := true, package := pkgB }
      ]
      imports := [
        { path := pkgB, receiverMatches := false },
        { path := aliasInA, receiverMatches := true }
      ]
    } = .directImport 0 := by
  simp [choose, validPackages, candidatePackage, selectImportWithSet, pkgA, pkgB]

theorem receiver_alias_match_selects_parent_package :
    choose {
      sourcePackage := [9]
      candidates := [{ hasSymbol := true, package := pkgA }]
      imports := [{ path := aliasInA, receiverMatches := true }]
    } = .parentImport 0 := by
  simp [choose, validPackages, candidatePackage, selectImportWithSet, pkgA, aliasInA]

theorem receiver_alias_mismatch_continues_to_later_imports :
    choose {
      sourcePackage := [9]
      candidates := [
        { hasSymbol := true, package := pkgA },
        { hasSymbol := true, package := pkgB }
      ]
      imports := [
        { path := aliasInA, receiverMatches := false },
        { path := aliasInB, receiverMatches := true }
      ]
    } = .parentImport 1 := by
  simp [choose, validPackages, candidatePackage, selectImportWithSet, pkgA, pkgB, aliasInA, aliasInB]

theorem receiver_alias_mismatch_alone_has_no_selection :
    choose {
      sourcePackage := [9]
      candidates := [{ hasSymbol := true, package := pkgA }]
      imports := [{ path := aliasInA, receiverMatches := false }]
    } = .none := by
  simp [choose, validPackages, candidatePackage, selectImportWithSet, pkgA, aliasInA]

theorem unrelated_imports_have_no_selection :
    choose {
      sourcePackage := [9]
      candidates := [{ hasSymbol := true, package := pkgA }]
      imports := [
        { path := [7], receiverMatches := true },
        { path := [7, 8], receiverMatches := true }
      ]
    } = .none := by
  simp [choose, validPackages, candidatePackage, selectImportWithSet, pkgA]

end ParserProofs.BundledStdlibPackageSelection

namespace ParserProofs.RuntimeArrayComponent

inductive Projection where
  | invariant (type : UInt32)
  | out (type : UInt32)
  | in_
  | star
  deriving DecidableEq, Repr

def elementType (anyType : UInt32) : Projection → UInt32
  | .invariant type | .out type => type
  | .in_ | .star => anyType

structure Lookup (m : Type → Type) where
  normalize : UInt32 → m UInt32
  parameter : UInt32 → m (Option UInt32)
  isReified : UInt32 → m Bool
  firstBound : UInt32 → m (Option UInt32)
  projection : UInt32 → m (Option Projection)

inductive Plan where
  | unknown
  | descriptors (reified : Option UInt32) (classifiers : List UInt32)
  deriving DecidableEq, Repr

def walk [Monad m] (lookup : Lookup m) (anyType : UInt32) (useReified : Bool)
    (input : UInt32) (activeTypes activeParameters classifiers : List UInt32) (fuel : Nat) : m Plan := do
  let type ← lookup.normalize input
  match fuel with
  | 0 => return .unknown
  | fuel + 1 =>
    if activeTypes.contains type then return .unknown
    let activeTypes := type :: activeTypes
    if let some parameter ← lookup.parameter type then
      if useReified then
        if ← lookup.isReified parameter then
          return .descriptors (some parameter) classifiers
      if activeParameters.contains parameter then return .unknown
      let bound ← lookup.firstBound parameter
      walk lookup anyType useReified (bound.getD anyType)
        activeTypes (parameter :: activeParameters) classifiers fuel
    else
      let classifiers := type :: classifiers
      match ← lookup.projection type with
      | none => return .descriptors none classifiers
      | some projection =>
        walk lookup anyType useReified (elementType anyType projection)
          activeTypes activeParameters classifiers fuel

private def walkFastGo [Monad m] (lookup : Lookup m) (anyType : UInt32) (useReified : Bool)
    (input : UInt32) (activeTypes activeParameters : Std.HashSet UInt32)
    (classifiers : List UInt32) (fuel : Nat) : m Plan := do
  let type ← lookup.normalize input
  match fuel with
  | 0 => return .unknown
  | fuel + 1 =>
    if activeTypes.contains type then return .unknown
    let activeTypes := activeTypes.insert type
    if let some parameter ← lookup.parameter type then
      if useReified then
        if ← lookup.isReified parameter then
          return .descriptors (some parameter) classifiers
      if activeParameters.contains parameter then return .unknown
      let bound ← lookup.firstBound parameter
      walkFastGo lookup anyType useReified (bound.getD anyType)
        activeTypes (activeParameters.insert parameter) classifiers fuel
    else
      let classifiers := type :: classifiers
      match ← lookup.projection type with
      | none => return .descriptors none classifiers
      | some projection =>
        walkFastGo lookup anyType useReified (elementType anyType projection)
          activeTypes activeParameters classifiers fuel

private def walkFast [Monad m] (lookup : Lookup m) (anyType : UInt32) (useReified : Bool)
    (input : UInt32) (activeTypes activeParameters classifiers : List UInt32) (fuel : Nat) : m Plan :=
  walkFastGo lookup anyType useReified input
    (Std.HashSet.ofList activeTypes) (Std.HashSet.ofList activeParameters) classifiers fuel

private theorem walkFastGo_eq {m : Type → Type} [Monad m] (lookup : Lookup m)
    (anyType : UInt32) (useReified : Bool)
    (input : UInt32) (activeTypes activeParameters classifiers : List UInt32)
    (typesSet paramsSet : Std.HashSet UInt32) (fuel : Nat)
    (htypes : ∀ k, typesSet.contains k = activeTypes.contains k)
    (hparams : ∀ k, paramsSet.contains k = activeParameters.contains k) :
    walkFastGo lookup anyType useReified input typesSet paramsSet classifiers fuel =
      walk lookup anyType useReified input activeTypes activeParameters classifiers fuel := by
  induction fuel generalizing input activeTypes activeParameters classifiers typesSet paramsSet with
  | zero => simp [walkFastGo, walk]
  | succ fuel ih =>
    rw [walkFastGo, walk]
    congr 1
    funext type
    simp only [htypes type]
    by_cases ht : activeTypes.contains type = true
    · simp [List.contains_iff_mem.mp ht]
    · simp only [ht, Bool.false_eq_true, ↓reduceIte]
      have htypes' : ∀ k, (typesSet.insert type).contains k = (type :: activeTypes).contains k := by
        intro k
        by_cases hk : k = type <;> simp [hk, Ne.symm, htypes k]
      congr 1
      funext mp
      cases mp with
      | some parameter =>
        dsimp only
        cases useReified with
        | true =>
          simp only [↓reduceIte]
          congr 1
          funext isReif
          cases isReif with
          | true => rfl
          | false =>
            simp only [Bool.false_eq_true, ↓reduceIte, hparams parameter]
            by_cases hp : activeParameters.contains parameter = true
            · simp [List.contains_iff_mem.mp hp]
            · simp only [hp, Bool.false_eq_true, ↓reduceIte]
              have hparams' : ∀ k, (paramsSet.insert parameter).contains k =
                  (parameter :: activeParameters).contains k := by
                intro k
                by_cases hk : k = parameter <;> simp [hk, Ne.symm, hparams k]
              congr 1
              funext bound
              exact ih (bound.getD anyType) (type :: activeTypes) (parameter :: activeParameters)
                classifiers (typesSet.insert type) (paramsSet.insert parameter) htypes' hparams'
        | false =>
          simp only [Bool.false_eq_true, ↓reduceIte, hparams parameter]
          by_cases hp : activeParameters.contains parameter = true
          · simp [List.contains_iff_mem.mp hp]
          · simp only [hp, Bool.false_eq_true, ↓reduceIte]
            have hparams' : ∀ k, (paramsSet.insert parameter).contains k =
                (parameter :: activeParameters).contains k := by
              intro k
              by_cases hk : k = parameter <;> simp [hk, Ne.symm, hparams k]
            congr 1
            funext bound
            exact ih (bound.getD anyType) (type :: activeTypes) (parameter :: activeParameters)
              classifiers (typesSet.insert type) (paramsSet.insert parameter) htypes' hparams'
      | none =>
        dsimp only
        congr 1
        funext proj
        cases proj with
        | none => rfl
        | some projection =>
          exact ih (elementType anyType projection) (type :: activeTypes) activeParameters
            (type :: classifiers) (typesSet.insert type) paramsSet htypes' hparams

@[csimp] private theorem walk_eq_fast : @walk = @walkFast := by
  funext m _ lookup anyType useReified input activeTypes activeParameters classifiers fuel
  symm
  exact walkFastGo_eq lookup anyType useReified input activeTypes activeParameters classifiers
    (Std.HashSet.ofList activeTypes) (Std.HashSet.ofList activeParameters) fuel (by simp) (by simp)

def plan [Monad m] (lookup : Lookup m) (anyType : UInt32) (useReified : Bool)
    (input : UInt32) : m Plan :=
  walk lookup anyType useReified input [] [] [] 64

theorem exhausted_discards_classifiers (lookup : Lookup Id) (anyType input : UInt32)
    (useReified : Bool) (types parameters classifiers : List UInt32) :
    walk lookup anyType useReified input types parameters classifiers 0 = .unknown := rfl

theorem repeated_type_discards_classifiers (lookup : Lookup Id) (anyType input : UInt32)
    (useReified : Bool) (types parameters classifiers : List UInt32) (fuel : Nat)
    (h : types.contains (lookup.normalize input) = true) :
    walk lookup anyType useReified input types parameters classifiers (fuel + 1) = .unknown := by
  rw [walk]
  change (if types.contains (lookup.normalize input) then Plan.unknown else _) = Plan.unknown
  rw [ite_eq_left h]

end ParserProofs.RuntimeArrayComponent

set_option warningAsError true

namespace ParserProofs.RuntimeObjectDiscovery

abbrev RDPath := List UInt8

structure RDNamedPath where
  name : RDPath
  path : RDPath
  deriving Repr, DecidableEq

structure RDABIEvidence where
  primaryBuildObjects : List RDPath
  secondaryBuildObjects : List RDPath
  flatObjects : List RDNamedPath
  deriving Repr, DecidableEq

structure RDProductDirectoryEvidence where
  name : RDPath
  objects : List RDPath
  abi : RDABIEvidence
  deriving Repr, DecidableEq

structure RDSearchRootEvidence where
  directObjects : List RDPath
  directABI : RDABIEvidence
  productDirectories : List RDProductDirectoryEvidence
  deriving Repr, DecidableEq

structure RDInput where
  roots : List RDSearchRootEvidence
  wholeModuleAllowed : Bool
  wholeModuleObjects : List RDNamedPath
  wholeModuleABI : RDABIEvidence
  deriving Repr, DecidableEq

def rdABIPaths (evidence : RDABIEvidence) : List RDPath :=
  if !evidence.primaryBuildObjects.isEmpty then
    evidence.primaryBuildObjects
  else if !evidence.secondaryBuildObjects.isEmpty then
    evidence.secondaryBuildObjects
  else
    let names := ["RuntimeABI.o".toUTF8.toList, "RuntimeABI.swift.o".toUTF8.toList]
    names.flatMap fun name =>
      (evidence.flatObjects.filter fun candidate => candidate.name == name).map fun candidate => candidate.path

def rdProductPaths (evidence : RDProductDirectoryEvidence) : List RDPath :=
  if evidence.objects.isEmpty then [] else evidence.objects ++ rdABIPaths evidence.abi

def rdRootPaths (evidence : RDSearchRootEvidence) : List RDPath :=
  if !evidence.directObjects.isEmpty then
    evidence.directObjects ++ rdABIPaths evidence.directABI
  else
    match evidence.productDirectories.find? fun directory =>
        (directory.name == "Runtime.build".toUTF8.toList ||
         directory.name == "Runtime-t.build".toUTF8.toList) && !directory.objects.isEmpty with
    | some directory => rdProductPaths directory
    | none => []

def rdFirstRootPaths : List RDSearchRootEvidence → List RDPath
  | [] => []
  | root :: rest =>
    let paths := rdRootPaths root
    if paths.isEmpty then rdFirstRootPaths rest else paths

def rdNamedPaths (names : List RDPath) (candidates : List RDNamedPath) : List RDPath :=
  names.flatMap fun name =>
    (candidates.filter fun candidate => candidate.name == name).map fun candidate => candidate.path

def rdPlan (input : RDInput) : List RDPath :=
  let normalPaths := rdFirstRootPaths input.roots
  if !normalPaths.isEmpty then
    normalPaths
  else if input.wholeModuleAllowed then
    let runtimePaths := rdNamedPaths
      ["Runtime.o".toUTF8.toList, "Runtime.swift.o".toUTF8.toList]
      input.wholeModuleObjects
    if runtimePaths.isEmpty then [] else runtimePaths ++ rdABIPaths input.wholeModuleABI
  else
    []

def rdPath (path : String) : RDPath := path.toUTF8.toList

def rdNamed (name path : String) : RDNamedPath :=
  ⟨rdPath name, rdPath path⟩

def rdNoABI : RDABIEvidence := ⟨[], [], []⟩

theorem rdDirectObjects_precede_product_directories :
    rdRootPaths ⟨[rdPath "RuntimeArray.swift.o"], rdNoABI,
      [⟨rdPath "Runtime.build", [rdPath "Runtime.o"], rdNoABI⟩]⟩ = [rdPath "RuntimeArray.swift.o"] := by
  decide +kernel

theorem rdFirst_nonempty_product_directory_is_selected :
    rdRootPaths ⟨[], rdNoABI,
      [⟨rdPath "Runtime.build", [], rdNoABI⟩,
       ⟨rdPath "Runtime-t.build", [rdPath "XCBuild/Runtime.o"], rdNoABI⟩,
       ⟨rdPath "Runtime.build", [rdPath "Later/Runtime.o"], rdNoABI⟩]⟩ =
      [rdPath "XCBuild/Runtime.o"] := by
  decide +kernel

theorem rdFirst_search_root_precedes_later_roots :
    rdFirstRootPaths
      [⟨[rdPath "llbuild/Runtime.swift.o"], rdNoABI, []⟩,
       ⟨[rdPath "scratch/Runtime.swift.o"], rdNoABI, []⟩] =
      [rdPath "llbuild/Runtime.swift.o"] := by
  decide +kernel

theorem rdPrimary_abi_build_precedes_secondary_and_flat_objects :
    rdABIPaths ⟨[rdPath "RuntimeABI.build/Primary.o"],
      [rdPath "RuntimeABI-t.build/Secondary.o"],
      [rdNamed "RuntimeABI.o" "RuntimeABI.o"]⟩ =
      [rdPath "RuntimeABI.build/Primary.o"] := by
  decide +kernel

theorem rdSecondary_abi_build_precedes_flat_objects :
    rdABIPaths ⟨[], [rdPath "RuntimeABI-t.build/Secondary.o"],
      [rdNamed "RuntimeABI.o" "RuntimeABI.o"]⟩ =
      [rdPath "RuntimeABI-t.build/Secondary.o"] := by
  decide +kernel

theorem rdFlat_abi_objects_use_exact_names_and_order :
    rdABIPaths ⟨[], [],
      [rdNamed "Other.o" "Other.o", rdNamed "RuntimeABI.swift.o" "RuntimeABI.swift.o",
       rdNamed "RuntimeABI.o" "RuntimeABI.o"]⟩ =
      [rdPath "RuntimeABI.o", rdPath "RuntimeABI.swift.o"] := by
  decide +kernel

theorem rdRuntime_objects_merge_with_selected_abi_objects :
    rdRootPaths ⟨[], rdNoABI,
      [⟨rdPath "Runtime-t.build", [rdPath "Runtime-t.build/Runtime.o"],
        ⟨[rdPath "RuntimeABI.build/RuntimeABI.o"], [], []⟩⟩]⟩ =
      [rdPath "Runtime-t.build/Runtime.o", rdPath "RuntimeABI.build/RuntimeABI.o"] := by
  decide +kernel

theorem rdWhole_module_fallback_uses_exact_names_and_is_gated :
    rdPlan ⟨[], true,
      [rdNamed "Modules/Runtime.o" "Modules/Runtime.o", rdNamed "CompilerCore.o" "CompilerCore.o",
       rdNamed "Runtime.swift.o" "Runtime.swift.o"], rdNoABI⟩ =
      [rdPath "Runtime.swift.o"] := by
  decide +kernel

theorem rdWhole_module_fallback_is_skipped_when_standard_objects_exist :
    rdPlan ⟨[⟨[rdPath "Runtime.build/Runtime.swift.o"], rdNoABI, []⟩], true,
      [rdNamed "Runtime.o" "Runtime.o"], rdNoABI⟩ =
      [rdPath "Runtime.build/Runtime.swift.o"] := by
  decide +kernel

theorem rdWhole_module_fallback_is_disabled_without_permission :
    rdPlan ⟨[], false, [rdNamed "Runtime.o" "Runtime.o"], rdNoABI⟩ = [] := by
  decide

end ParserProofs.RuntimeObjectDiscovery

namespace ParserProofs.RuntimePackageRootSelection

structure Candidate where
  origin : Nat
  status : Nat
  deriving Repr, BEq

def statusAt (candidates : Array Candidate) (position : Nat) : Nat :=
  (candidates[position]?).map Candidate.status |>.getD 0

def indicesForOrigin (candidates : Array Candidate) (origin : Nat) : List Nat :=
  (List.range candidates.size).filter fun position =>
    ((candidates[position]?).map Candidate.origin |>.getD 3) == origin

def searchOrder (hasExecutable : Bool) : Array Nat :=
  if hasExecutable then #[0, 1] else #[1]

def orderedSearchIndices (candidates : Array Candidate) : List Nat :=
  indicesForOrigin candidates 0 ++
    indicesForOrigin candidates 1 ++
    indicesForOrigin candidates 3

def firstWithStatus (candidates : Array Candidate) (status : Nat) : Option Nat :=
  (orderedSearchIndices candidates).find? fun position => statusAt candidates position == status

def explicitIndex (candidates : Array Candidate) : Option Nat :=
  (indicesForOrigin candidates 2).find? fun _ => true

def select (isOverride : Bool) (candidates : Array Candidate) : Array Nat :=
  if isOverride then
    match explicitIndex candidates with
    | none => #[3, 0]
    | some position =>
      match statusAt candidates position with
      | 1 => #[4, position]
      | 2 => #[5, position]
      | _ => #[3, position]
  else
    match firstWithStatus candidates 1 with
    | some position => #[1, position]
    | none =>
      match firstWithStatus candidates 2 with
      | some position => #[2, position]
      | none => #[0, 0]

theorem searchOrder_executable_before_source :
    searchOrder true = #[0, 1] ∧ searchOrder false = #[1] := by
  decide

theorem executable_candidate_wins_even_when_listed_after_source :
    select false #[{ origin := 1, status := 1 }, { origin := 0, status := 1 }] = #[1, 1] := by
  decide

theorem source_candidate_follows_rejected_executable :
    select false #[{ origin := 1, status := 1 }, { origin := 0, status := 2 }] = #[1, 0] := by
  decide

theorem first_rejection_follows_search_priority :
    select false #[{ origin := 1, status := 2 }, { origin := 0, status := 2 }] = #[2, 1] := by
  decide

theorem explicit_override_blocks_normal_candidates :
    select true #[{ origin := 1, status := 1 }, { origin := 2, status := 2 }] = #[5, 1] := by
  decide

end ParserProofs.RuntimePackageRootSelection

namespace ParserProofs.RuntimeReflectionRecord

inductive RecordInputs where
  | none
  | nominal
  | function
  | constructor
  deriving DecidableEq

def recordInputs (kind : Nat) : RecordInputs :=
  if [ParserProofs.GeneratedEnumCodes.symbolKindClass,
      ParserProofs.GeneratedEnumCodes.symbolKindInterface,
      ParserProofs.GeneratedEnumCodes.symbolKindObject,
      ParserProofs.GeneratedEnumCodes.symbolKindEnumClass,
      ParserProofs.GeneratedEnumCodes.symbolKindAnnotationClass].contains kind then
    .nominal
  else if kind == ParserProofs.GeneratedEnumCodes.symbolKindFunction then
    .function
  else if kind == ParserProofs.GeneratedEnumCodes.symbolKindConstructor then
    .constructor
  else
    .none

inductive SignatureLookup where
  | materialize
  | knownOnly
  deriving DecidableEq

def signatureLookup (hasIndex : Bool) : SignatureLookup :=
  if hasIndex then .knownOnly else .materialize

inductive AritySource where
  | zero
  | signature
  | index
  deriving DecidableEq

structure CallableProjection where
  aritySource : AritySource
  isSuspend : Bool
  isInline : Bool
  deriving DecidableEq

def projectCallable (hasIndex hasSignature signatureSuspend symbolSuspend inlineSymbol : Bool) :
    CallableProjection :=
  if hasSignature then
    ⟨.signature, signatureSuspend, inlineSymbol⟩
  else if hasIndex then
    ⟨.index, symbolSuspend, inlineSymbol⟩
  else
    ⟨.zero, false, false⟩

theorem indexedSignatureLookupNeverMaterializes : signatureLookup true = .knownOnly := rfl

theorem legacySignatureLookupMaterializes : signatureLookup false = .materialize := rfl

theorem knownSignatureTakesPrecedence (hasIndex signatureSuspend symbolSuspend inlineSymbol : Bool) :
    projectCallable hasIndex true signatureSuspend symbolSuspend inlineSymbol =
      ⟨.signature, signatureSuspend, inlineSymbol⟩ := rfl

theorem indexSuppliesFallback (signatureSuspend symbolSuspend inlineSymbol : Bool) :
    projectCallable true false signatureSuspend symbolSuspend inlineSymbol =
      ⟨.index, symbolSuspend, inlineSymbol⟩ := rfl

theorem missingSignatureAndIndexClearCallableMetadata (signatureSuspend symbolSuspend inlineSymbol : Bool) :
    projectCallable false false signatureSuspend symbolSuspend inlineSymbol =
      ⟨.zero, false, false⟩ := rfl

end ParserProofs.RuntimeReflectionRecord

namespace ParserProofs.RuntimeVariant

/-- Attribute classes supplied by Swift. Zero is an omitted attribute; other
values are the exact Gradle values relevant to runtime variant selection. -/
structure RVVariant where
  category : Nat
  usage : Nat
  platform : Nat
  environment : Nat
  elements : Nat

private def rvAt (variants : Array RVVariant) (position : Nat) : RVVariant :=
  (variants[position]?).getD { category := 2, usage := 2, platform := 3, environment := 3, elements := 3 }

/-- Eligibility matches the legacy `runtimeScore`: omitted category defaults to
library, usage must be java-runtime, platform must be Android/JVM or omitted,
and library elements must be jar/aar or omitted (omitted means jar). -/
def rvEligible (variant : RVVariant) : Bool :=
  (variant.category == 0 || variant.category == 1) &&
    variant.usage == 1 &&
    (variant.platform == 0 || variant.platform == 1 || variant.platform == 2) &&
    (variant.elements == 0 || variant.elements == 1 || variant.elements == 2)

/-- Scoring is naturally nonnegative: platform gives 1/2/4 and standard-jvm
subtracts at most one. Android environment adds two; unknown environment is neutral. -/
def rvScore (variant : RVVariant) : Nat :=
  let platform :=
    match variant.platform with
    | 1 => 4
    | 2 => 2
    | _ => 1
  let bonus := if variant.environment == 1 then 2 else 0
  let penalty := if variant.environment == 2 then 1 else 0
  platform + bonus - penalty

private def rvCompare (variants : Array RVVariant) (left right : Nat) : Ordering :=
  compare (rvScore (rvAt variants left)) (rvScore (rvAt variants right))

/-- `position` is an eligible first maximum: no eligible candidate has a larger
score, and no earlier eligible candidate has the same score. -/
def rvFirstMax (variants : Array RVVariant) (pool : List Nat) (position : Nat) : Bool :=
  pool.contains position &&
    pool.all fun other =>
      rvCompare variants other position != .gt &&
        (if other < position then rvCompare variants other position != .eq else true)

def rvPoolPositions (variants : Array RVVariant) : List Nat :=
  (List.range variants.size).filter fun position => rvEligible (rvAt variants position)

def rvSelect (variants : Array RVVariant) : Option Nat :=
  let pool := rvPoolPositions variants
  pool.find? fun position => rvFirstMax variants pool position

theorem rvSelect_iff (variants : Array RVVariant) (position : Nat) :
    rvSelect variants = some position ↔
      rvFirstMax variants (rvPoolPositions variants) position = true ∧
        ∃ before after, rvPoolPositions variants = before ++ position :: after ∧
          ∀ other ∈ before, rvFirstMax variants (rvPoolPositions variants) other = false := by
  simpa [rvSelect] using
    (List.find?_eq_some_iff_append (xs := rvPoolPositions variants)
      (p := fun candidate => rvFirstMax variants (rvPoolPositions variants) candidate)
      (b := position))

theorem rvSelect_eligible {variants : Array RVVariant} {position : Nat}
    (selected : rvSelect variants = some position) :
    rvEligible (rvAt variants position) = true := by
  have specification := (rvSelect_iff variants position).mp selected
  obtain ⟨before, after, poolShape, _⟩ := specification.2
  have member : position ∈ rvPoolPositions variants := by
    rw [poolShape]
    exact List.mem_append.2 (Or.inr List.mem_cons_self)
  simp [rvPoolPositions] at member
  exact member.2

end ParserProofs.RuntimeVariant

set_option warningAsError true

namespace ParserProofs.StdlibArtifactCompatibility

def units (value : String) : List Nat := value.toList.map Char.toNat

inductive Profile where
  | full
  | minimal
  deriving DecidableEq, Repr

inductive Rejection where
  | formatVersion
  | moduleName
  | libraryKind
  | kotlinLanguageVersion
  | compilerVersion
  | target
  | profile
  | manifestHash
  deriving DecidableEq, Repr

inductive Decision where
  | compatible (formatVersion : Nat) (profile : Profile)
  | rejected (reason : Rejection) (profile : Profile)
  deriving DecidableEq, Repr

def profileUnits : Profile → List Nat
  | .full => units "full"
  | .minimal => units "minimal"

def profileFromManifest (raw : Option (List Nat)) : Profile :=
  if raw == some (units "minimal") then .minimal else .full

def compatibilityDecision
    (formatVersion : Option Nat)
    (moduleName libraryKind kotlinLanguageVersion compilerVersion target rawProfile stdlibManifestHash : Option (List Nat))
    (expectedKotlinLanguageVersion expectedCompilerVersion expectedTarget requestedProfile expectedManifestHash : List Nat) :
    Decision :=
  let profile := profileFromManifest rawProfile
  if formatVersion != some 1 && formatVersion != some 2 then
    .rejected .formatVersion profile
  else if moduleName != some (units "KSwiftKStdlib") then
    .rejected .moduleName profile
  else if libraryKind != some (units "stdlib") then
    .rejected .libraryKind profile
  else if kotlinLanguageVersion != some expectedKotlinLanguageVersion then
    .rejected .kotlinLanguageVersion profile
  else if compilerVersion != some expectedCompilerVersion then
    .rejected .compilerVersion profile
  else if target != some expectedTarget then
    .rejected .target profile
  else if profileUnits profile != requestedProfile then
    .rejected .profile profile
  else if stdlibManifestHash != some expectedManifestHash then
    .rejected .manifestHash profile
  else
    .compatible (formatVersion.getD 0) profile

private def validInput (profile : Option (List Nat) := none) :
    Option Nat × Option (List Nat) × Option (List Nat) × Option (List Nat) ×
      Option (List Nat) × Option (List Nat) × Option (List Nat) × Option (List Nat) :=
  (some 1, some (units "KSwiftKStdlib"), some (units "stdlib"), some (units "2.4.20"),
    some (units "compiler"), some (units "aarch64-apple-macosx"), profile,
    some (units "hash"))

theorem manifest_v1_is_compatible :
    let (version, moduleName, kind, kotlinVersion, compilerVersion, target, profile, hash) := validInput
    compatibilityDecision version moduleName kind kotlinVersion compilerVersion target profile hash
      (units "2.4.20") (units "compiler") (units "aarch64-apple-macosx") (units "full") (units "hash") =
      .compatible 1 .full := by
  decide

theorem manifest_v2_is_compatible :
    compatibilityDecision (some 2) (some (units "KSwiftKStdlib")) (some (units "stdlib"))
      (some (units "2.4.20")) (some (units "compiler")) (some (units "aarch64-apple-macosx"))
      (some (units "minimal")) (some (units "hash")) (units "2.4.20") (units "compiler")
      (units "aarch64-apple-macosx") (units "minimal") (units "hash") = .compatible 2 .minimal := by
  decide

theorem format_version_precedes_all_other_errors :
    compatibilityDecision (some 3) none none none none none (some (units "minimal")) none
      (units "wrong") (units "wrong") (units "wrong") (units "minimal") (units "wrong") =
      .rejected .formatVersion .minimal := by
  decide

theorem module_name_precedes_library_kind :
    compatibilityDecision (some 1) (some (units "wrong")) (some (units "wrong"))
      (some (units "wrong")) (some (units "wrong")) (some (units "wrong")) none none
      (units "2.4.20") (units "compiler") (units "aarch64-apple-macosx") (units "full")
      (units "hash") = .rejected .moduleName .full := by
  decide

theorem profile_omission_defaults_to_full :
    compatibilityDecision (some 1) (some (units "KSwiftKStdlib")) (some (units "stdlib"))
      (some (units "2.4.20")) (some (units "compiler")) (some (units "aarch64-apple-macosx"))
      none (some (units "hash")) (units "2.4.20") (units "compiler") (units "aarch64-apple-macosx")
      (units "full") (units "hash") = .compatible 1 .full := by
  decide

theorem invalid_profile_defaults_to_full :
    compatibilityDecision (some 1) (some (units "KSwiftKStdlib")) (some (units "stdlib"))
      (some (units "2.4.20")) (some (units "compiler")) (some (units "aarch64-apple-macosx"))
      (some (units "invalid")) (some (units "hash")) (units "2.4.20") (units "compiler")
      (units "aarch64-apple-macosx") (units "full") (units "hash") = .compatible 1 .full := by
  decide

end ParserProofs.StdlibArtifactCompatibility

set_option warningAsError true

namespace ParserProofs.StdlibArtifactResolution

inductive ExplicitArtifactStatus where
  | absent
  | pending
  | valid
  | invalid
  deriving DecidableEq

inductive PackagedArtifactStatus where
  | missing
  | invalid
  | valid
  deriving DecidableEq

inductive CacheDirectoryStatus where
  | pending
  | available
  | unavailable
  deriving DecidableEq

inductive ResolutionAction where
  | invalidInput
  | inspectExplicit
  | useExplicit
  | rejectExplicit
  | loadPackagedCandidates
  | inspectPackaged (index : Nat)
  | usePackaged (index : Nat)
  | resolveCacheDirectory
  | buildFromCache
  | cacheUnavailable
  deriving DecidableEq

def artifactCandidatePaths (profile : Nat) : List String :=
  let fileName := if profile == 0 then "KSwiftKStdlib.kklib" else "KSwiftKStdlibMinimal.kklib"
  [fileName,
   "stdlib/" ++ fileName,
   "KSwiftK_CompilerCore.resources/" ++ fileName,
   "KSwiftK_CompilerCore.bundle/Contents/Resources/" ++ fileName,
   "CompilerCore_CompilerCore.resources/" ++ fileName,
   "../lib/kswiftk/stdlib/" ++ fileName]

def firstValidIndex : List PackagedArtifactStatus → Nat → Option Nat
  | [], _ => none
  | .valid :: _, index => some index
  | _ :: rest, index => firstValidIndex rest (index + 1)

def nextAction
    (explicit : ExplicitArtifactStatus)
    (candidateCount : Option Nat)
    (checkedCandidates : List PackagedArtifactStatus)
    (cache : CacheDirectoryStatus) : ResolutionAction :=
  match explicit with
  | .pending => .inspectExplicit
  | .valid => .useExplicit
  | .invalid => .rejectExplicit
  | .absent =>
    match candidateCount with
    | none =>
      if checkedCandidates.isEmpty then .loadPackagedCandidates else .invalidInput
    | some count =>
      if checkedCandidates.length > count then .invalidInput
      else
        match firstValidIndex checkedCandidates 0 with
        | some index => .usePackaged index
        | none =>
          if checkedCandidates.length < count then
            .inspectPackaged checkedCandidates.length
          else
            match cache with
            | .pending => .resolveCacheDirectory
            | .available => .buildFromCache
            | .unavailable => .cacheUnavailable

def actionWords : ResolutionAction → Nat × Nat
  | .invalidInput => (0, 0)
  | .inspectExplicit => (1, 0)
  | .useExplicit => (2, 0)
  | .rejectExplicit => (3, 0)
  | .loadPackagedCandidates => (4, 0)
  | .inspectPackaged index => (5, index)
  | .usePackaged index => (6, index)
  | .resolveCacheDirectory => (7, 0)
  | .buildFromCache => (8, 0)
  | .cacheUnavailable => (9, 0)

theorem full_profile_candidate_paths :
    artifactCandidatePaths 0 =
      ["KSwiftKStdlib.kklib",
       "stdlib/KSwiftKStdlib.kklib",
       "KSwiftK_CompilerCore.resources/KSwiftKStdlib.kklib",
       "KSwiftK_CompilerCore.bundle/Contents/Resources/KSwiftKStdlib.kklib",
       "CompilerCore_CompilerCore.resources/KSwiftKStdlib.kklib",
       "../lib/kswiftk/stdlib/KSwiftKStdlib.kklib"] := by
  rfl

theorem minimal_profile_candidate_paths :
    artifactCandidatePaths 1 =
      ["KSwiftKStdlibMinimal.kklib",
       "stdlib/KSwiftKStdlibMinimal.kklib",
       "KSwiftK_CompilerCore.resources/KSwiftKStdlibMinimal.kklib",
       "KSwiftK_CompilerCore.bundle/Contents/Resources/KSwiftKStdlibMinimal.kklib",
       "CompilerCore_CompilerCore.resources/KSwiftKStdlibMinimal.kklib",
       "../lib/kswiftk/stdlib/KSwiftKStdlibMinimal.kklib"] := by
  rfl

theorem explicit_validation_precedes_packaged_candidates :
    nextAction .pending none [] .pending = .inspectExplicit := by
  rfl

theorem valid_explicit_artifact_wins :
    nextAction .valid none [] .pending = .useExplicit := by
  rfl

theorem invalid_explicit_artifact_is_rejected :
    nextAction .invalid none [] .pending = .rejectExplicit := by
  rfl

theorem packaged_candidates_are_checked_in_order :
    nextAction .absent (some 6) [.missing, .invalid] .pending = .inspectPackaged 2 := by
  rfl

theorem first_valid_packaged_candidate_wins :
    nextAction .absent (some 6) [.invalid, .valid, .valid] .pending = .usePackaged 1 := by
  rfl

theorem cache_follows_all_rejected_packaged_candidates :
    nextAction .absent (some 6) [.missing, .invalid, .missing, .invalid, .missing, .invalid] .pending =
      .resolveCacheDirectory := by
  rfl

theorem available_cache_is_built_after_packaged_candidates :
    nextAction .absent (some 0) [] .available = .buildFromCache := by
  rfl

theorem available_cache_is_built_after_all_rejected_packaged_candidates :
    nextAction .absent (some 6) [.missing, .invalid, .missing, .invalid, .missing, .invalid] .available =
      .buildFromCache := by
  rfl

theorem unavailable_cache_is_reported_after_packaged_candidates :
    nextAction .absent (some 0) [] .unavailable = .cacheUnavailable := by
  rfl

theorem unavailable_cache_is_reported_after_all_rejected_packaged_candidates :
    nextAction .absent (some 6) [.missing, .invalid, .missing, .invalid, .missing, .invalid] .unavailable =
      .cacheUnavailable := by
  rfl

end ParserProofs.StdlibArtifactResolution

namespace ParserProofs.StdlibDelegateFactory

inductive Shape where
  | other
  | bareName
  | bareCall
  | memberCall
  | callOfMember
  deriving DecidableEq

inductive Kind where
  | custom
  | lazy
  | observable
  | vetoable
  | notNull
  deriving DecidableEq

def select : Shape → Kind → Kind
  | .bareName, .lazy => .lazy
  | .bareCall, kind => kind
  | .memberCall, .observable | .callOfMember, .observable => .observable
  | .memberCall, .vetoable | .callOfMember, .vetoable => .vetoable
  | .memberCall, .notNull | .callOfMember, .notNull => .notNull
  | _, _ => .custom

theorem bareName_isLazy_iff (kind : Kind) :
    select .bareName kind = .lazy ↔ kind = .lazy := by
  cases kind <;> simp [select]

theorem memberCall_matchesWrappedCall (kind : Kind) :
    select .memberCall kind = select .callOfMember kind := by
  cases kind <;> rfl

theorem selectsLazy_iff (shape : Shape) (kind : Kind) :
    select shape kind = .lazy ↔ (shape = .bareName ∨ shape = .bareCall) ∧ kind = .lazy := by
  cases shape <;> cases kind <;> simp [select]

end ParserProofs.StdlibDelegateFactory

/-! Minimal-profile stdlib package inclusion decisions. -/
namespace ParserProofs.StdlibPackageInclusion

abbrev SPBytes := List UInt8

structure SPInput where
  /-- `0` is the full profile; every other value is minimal. -/
  profile : Nat
  exactExcluded : List SPBytes
  prefixExcluded : List SPBytes
  packages : List SPBytes
  deriving DecidableEq

private def utf8 (text : String) : SPBytes := text.toUTF8.toList

/-- A hierarchical exclusion matches the package itself or a `.`-separated
child package, never a sibling that merely shares leading characters. -/
def spPrefixMatches (excludedPrefix package : SPBytes) : Bool :=
  excludedPrefix == package ||
    (package.take excludedPrefix.length == excludedPrefix &&
      match package.drop excludedPrefix.length with
      | 46 :: _ => true
      | _ => false)

def spExcluded (input : SPInput) (package : SPBytes) : Bool :=
  input.exactExcluded.contains package ||
    input.prefixExcluded.any fun excludedPrefix => spPrefixMatches excludedPrefix package

def spIncludes (input : SPInput) (package : SPBytes) : Bool :=
  input.profile == 0 || !(spExcluded input package)

/-- Package inclusion decisions in input order. -/
def spDecisions (input : SPInput) : List Bool :=
  input.packages.map (spIncludes input)

private def packageMarker : List UInt64 :=
  ("package ".toUTF8.toList).map fun byte => UInt64.ofNat byte.toNat

private def lineSuffix : List UInt64 → SPBytes → SPBytes
  | 13 :: 10 :: rest, reversed => lineSuffix rest (10 :: 13 :: reversed)
  | 10 :: _, reversed => reversed.reverse
  | word :: rest, reversed => lineSuffix rest (UInt8.ofNat word.toNat :: reversed)
  | [], reversed => reversed.reverse

private def firstPackageSuffix : List UInt64 → Bool → SPBytes
  | 13 :: 10 :: rest, _ => firstPackageSuffix rest false
  | 10 :: rest, _ => firstPackageSuffix rest true
  | word :: rest, lineStart =>
    if lineStart && packageMarker.isPrefixOf (word :: rest) then
      lineSuffix ((word :: rest).drop packageMarker.length) []
    else
      firstPackageSuffix rest false
  | [], _ => []

private def foundationWhitespace (c : Char) : Bool :=
  let n := c.toNat
  n == 0x09 || n == 0x20 || n == 0xA0 || n == 0x1680 ||
    (0x2000 <= n && n <= 0x200B) || n == 0x202F || n == 0x205F || n == 0x3000

private def trimMatching (chars : List Char) (predicate : Char → Bool) : List Char :=
  ((chars.dropWhile predicate).reverse.dropWhile predicate).reverse

/- The Swift transport sets bit 8 on ASCII bytes whose character spans more
   than one scalar. The marker must end on a Swift Character boundary. CRLF
   also forms one Character, so only a bare LF delimits a line. -/
def spDeclaredPackage (source : List UInt64) : SPBytes :=
  match String.fromUTF8? ⟨(firstPackageSuffix source true).toArray⟩ with
  | none => []
  | some suffix =>
    let chars := trimMatching suffix.toList foundationWhitespace
    utf8 (String.ofList (trimMatching chars (· == ';')))

theorem spDeclaredPackage_first_match_concrete :
    spDeclaredPackage
      (("\n package ignored\npackage \u00a0kotlin.test;;\t\npackage kotlin.io\n".toUTF8.toList).map
        fun byte => UInt64.ofNat byte.toNat) = utf8 "kotlin.test" := by
  decide +kernel

theorem spDeclaredPackage_crlf_is_one_character_concrete :
    spDeclaredPackage
      (("header\r\npackage kotlin.test\r\n".toUTF8.toList).map
        fun byte => UInt64.ofNat byte.toNat) = [] := by
  decide +kernel

theorem spFull_accepts_all (exactExcluded prefixExcluded : List SPBytes) (packages : List SPBytes) :
    spDecisions ⟨0, exactExcluded, prefixExcluded, packages⟩ =
      packages.map (fun _ => true) := by
  simp [spDecisions, spIncludes]

theorem spPrefix_matches_dot_child (excludedPrefix suffix : SPBytes) :
    spPrefixMatches excludedPrefix (excludedPrefix ++ 46 :: suffix) = true := by
  simp [spPrefixMatches]

theorem spPrefix_boundary_concrete :
    spDecisions {
      profile := 1,
      exactExcluded := [],
      prefixExcluded := [utf8 "kotlin.test"],
      packages := [utf8 "kotlin.test", utf8 "kotlin.test.assertions", utf8 "kotlin.testing"]
    } = [false, false, true] := by
  decide +kernel

theorem spExact_does_not_propagate_concrete :
    spDecisions {
      profile := 1,
      exactExcluded := [utf8 "kotlinx.atomicfu"],
      prefixExcluded := [],
      packages := [utf8 "kotlinx.atomicfu", utf8 "kotlinx.atomicfu.locks"]
    } = [false, true] := by
  decide +kernel

theorem spOutput_order_is_input_order_concrete :
    spDecisions {
      profile := 1,
      exactExcluded := [],
      prefixExcluded := [utf8 "kotlin.test"],
      packages := [utf8 "kotlin.testing", utf8 "kotlin.test.assertions", utf8 "kotlin.collections"]
    } = [true, false, true] := by
  decide +kernel

end ParserProofs.StdlibPackageInclusion

/-!
# Bundled stdlib template expansion plan (KUU-4948)

Models the directive state machine of `BundledStdlibTemplate.expand`. The
host pre-parses each physical line into a fixed-size record (strings are
interned host-side), the Lean scan validates the section transitions and
conditional structure, and returns the first error or the expansion plan:
per-line roles (header / body / skipped) plus the condition snapshot of each
body line. File/type ordering and text stamping stay in the host.

Line classes: 0 content, 1 file, 2 header, 3 body, 4 only, 5 except,
6 else, 7 end, 8 note, 9 emptyDirective, 10 unknownDirective.

Per-line record: `cls`, `types` (type bit positions, up to 8), `typeCount`,
`flags` — bit0: badPlaceholder, bit1: prologueTolerated (empty or comment),
bit2: nameInvalid (file directive: missing/duplicate/slashed name or no
type arguments).
-/

namespace ParserProofs

structure STLine where
  cls : Nat
  typeCount : Nat
  types : Array Nat
  flags : Nat
  deriving Repr

inductive STSection where
  | prologue | header | body
  deriving Repr, DecidableEq

structure STCond where
  typeMask : Nat
  keepsListed : Bool
  hasElse : Bool
  deriving Repr

structure STState where
  sect : STSection
  sawFile : Bool
  knownMask : Nat
  openCond : Option STCond
  /-- per-line roles, reversed: 0 skipped, 1 header, 2 body -/
  roles : List Nat
  /-- per-line condition snapshots for body lines, reversed: (mask, keeps) -/
  conds : List (Nat × Nat)
  deriving Repr

inductive STError where
  | eofMissingSections
  | eofUnterminated
  | at (line : Nat) (reason : Nat)
  deriving Repr, DecidableEq

/-- reason codes: 1 unknown placeholder, 2 expected directive before header,
    3 empty directive, 4 bad file usage, 5 header/body before file,
    6 nested conditional, 7 unknown types in only/except,
    8 unexpected else, 9 unexpected end, 10 unexpected directive -/

def STLine.flag (l : STLine) (bit : Nat) : Bool := l.flags &&& bit != 0

def typeMaskOf (l : STLine) : Nat :=
  l.types.foldl (fun acc pos => acc ||| (1 <<< pos)) 0

/-- One line step. Returns updated state or an error. -/
def stStep (st : STState) (l : STLine) (line : Nat) : STState ⊕ STError :=
  if l.cls == 0 then
    -- content line
    match st.sect with
    | .header =>
      .inl { st with roles := 1 :: st.roles, conds := (0, 0) :: st.conds }
    | .body =>
      if l.flag 1 then .inr (.at line 1)
      else
        let (m, k) := match st.openCond with
          | none => (0, 0)
          | some c => (c.typeMask, if c.keepsListed then 1 else 0)
        .inl { st with roles := 2 :: st.roles, conds := (m, k) :: st.conds }
    | .prologue =>
      if l.flag 2 then .inl { st with roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
      else .inr (.at line 2)
  else if l.cls == 9 then .inr (.at line 3)
  else if l.cls == 10 then .inr (.at line 10)
  else if l.cls == 8 then
    -- note: tolerated everywhere
    .inl { st with roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
  else if l.cls == 1 then
    -- file: prologue only, usage validated host-side into flags bit2
    if st.sect != .prologue then .inr (.at line 10)
    else if l.flag 8 then .inr (.at line 13)
    else if l.flag 4 || l.typeCount == 0 then .inr (.at line 4)
    else .inl { st with
      sawFile := true
      knownMask := st.knownMask ||| typeMaskOf l
      roles := 0 :: st.roles
      conds := (0, 0) :: st.conds }
  else if l.cls == 2 || l.cls == 3 then
    -- header / body transitions
    let target := if l.cls == 2 then STSection.header else STSection.body
    let allowed := match st.sect, l.cls with
      | .prologue, _ => true
      | .header, 3 => true
      | _, _ => false
    if !allowed then .inr (.at line 10)
    else if !st.sawFile then .inr (.at line 5)
    else .inl { st with sect := target, roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
  else if l.cls == 4 || l.cls == 5 then
    if st.sect != .body then .inr (.at line 10)
    else if st.openCond.isSome then .inr (.at line 6)
    else if l.typeCount == 0 || l.types.any (fun pos => st.knownMask &&& (1 <<< pos) == 0) then .inr (.at line 7)
    else .inl { st with
      openCond := some ⟨typeMaskOf l, l.cls == 4, false⟩
      roles := 0 :: st.roles
      conds := (0, 0) :: st.conds }
  else if l.cls == 6 then
    if st.sect != .body then .inr (.at line 10)
    else match st.openCond with
      | none => .inr (.at line 8)
      | some c =>
        if c.hasElse then .inr (.at line 8)
        else
          let c' : STCond := { c with keepsListed := !c.keepsListed, hasElse := true }
          .inl { st with openCond := some c', roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
  else if l.cls == 7 then
    if st.sect != .body then .inr (.at line 10)
    else if st.openCond.isNone then .inr (.at line 9)
    else .inl { st with openCond := none, roles := 0 :: st.roles, conds := (0, 0) :: st.conds }
  else .inr (.at line 10)

def stScanAux : List STLine → Nat → STState → STState ⊕ STError
  | [], _, st => .inl st
  | l :: rest, line, st =>
    match stStep st l line with
    | .inr e => .inr e
    | .inl st' => stScanAux rest (line + 1) st'

structure STPlan where
  roles : List Nat
  conds : List (Nat × Nat)
  deriving Repr, DecidableEq

def stScan (lines : List STLine) : STPlan ⊕ STError :=
  match stScanAux lines 1 ⟨.prologue, false, 0, none, [], []⟩ with
  | .inr e => .inr e
  | .inl st =>
    if st.sect != .body then .inr .eofMissingSections
    else if st.openCond.isSome then .inr .eofUnterminated
    else .inl ⟨st.roles.reverse, st.conds.reverse⟩

end ParserProofs

namespace ParserProofs

inductive CarrierChoice where
  | eraseUnderlying
  | nullableReferenceUnderlying
  | keepBoxed
  deriving DecidableEq, Repr

def carrierStep (nullable underlyingIsReference underlyingIsNullable : Bool) : CarrierChoice :=
  if !nullable then .eraseUnderlying
  else if underlyingIsReference && !underlyingIsNullable then .nullableReferenceUnderlying
  else .keepBoxed

theorem erase_only_for_nonnullable (nullable underlyingIsReference underlyingIsNullable : Bool) :
    carrierStep nullable underlyingIsReference underlyingIsNullable = .eraseUnderlying → nullable = false := by
  revert nullable underlyingIsReference underlyingIsNullable
  decide

theorem nullable_choice_is_reference_backed (underlyingIsNullable : Bool) :
    carrierStep true true underlyingIsNullable = .nullableReferenceUnderlying → underlyingIsNullable = false := by
  revert underlyingIsNullable
  decide

theorem boxed_means_no_safe_carrier (nullable underlyingIsReference underlyingIsNullable : Bool) :
    carrierStep nullable underlyingIsReference underlyingIsNullable = .keepBoxed →
    underlyingIsReference = false ∨ underlyingIsNullable = true := by
  revert nullable underlyingIsReference underlyingIsNullable
  decide

end ParserProofs

set_option warningAsError true

namespace ParserProofs.ValueClassReadPlan

inductive ReadAction where
  | keepRuntimeRead
  | copyNullableUnderlyingRawPayload
  | normalizePrimitivePayload
  | unboxNullableReferenceBox
  | copyPayload
deriving Repr, DecidableEq

structure Input where
  executingConstructorThis : Bool
  valueClassReceiver : Bool
  nullableUnderlyingReceiver : Bool
  nullableUnderlyingRepresentation : Bool
  primitivePayloadUnbox : Bool
  nullableReferenceBackedReceiver : Bool
  nonNullValueClassReceiver : Bool
  receiverAlreadyRawPayload : Bool
deriving Repr, DecidableEq

def readAction (input : Input) : ReadAction :=
  if input.executingConstructorThis || !input.valueClassReceiver || input.nullableUnderlyingReceiver then
    .keepRuntimeRead
  else if input.nullableUnderlyingRepresentation then
    .copyNullableUnderlyingRawPayload
  else if input.primitivePayloadUnbox then
    .normalizePrimitivePayload
  else if input.nullableReferenceBackedReceiver then
    .unboxNullableReferenceBox
  else
    .copyPayload

def usesZeroClassID (input : Input) : Bool :=
  readAction input == .normalizePrimitivePayload && input.receiverAlreadyRawPayload

def marksRawPayload (input : Input) : Bool :=
  readAction input == .copyNullableUnderlyingRawPayload ||
    (readAction input == .copyPayload && input.nonNullValueClassReceiver)

theorem executing_constructor_this_keeps_runtime_read (input : Input)
    (executing : input.executingConstructorThis = true) :
    readAction input = .keepRuntimeRead := by
  simp [readAction, executing]

theorem non_value_class_receiver_keeps_runtime_read (input : Input)
    (notValueClass : input.valueClassReceiver = false) :
    readAction input = .keepRuntimeRead := by
  simp [readAction, notValueClass]

theorem nullable_underlying_receiver_keeps_runtime_read (input : Input)
    (nullableReceiver : input.nullableUnderlyingReceiver = true) :
    readAction input = .keepRuntimeRead := by
  simp [readAction, nullableReceiver]

theorem nullable_underlying_representation_copies_raw_payload (input : Input)
    (valid : input.executingConstructorThis = false)
    (valueClass : input.valueClassReceiver = true)
    (notNullableReceiver : input.nullableUnderlyingReceiver = false)
    (nullableRepresentation : input.nullableUnderlyingRepresentation = true) :
    readAction input = .copyNullableUnderlyingRawPayload := by
  simp [readAction, valid, valueClass, notNullableReceiver, nullableRepresentation]

theorem primitive_payload_is_normalized_before_reference_unbox (input : Input)
    (valid : input.executingConstructorThis = false)
    (valueClass : input.valueClassReceiver = true)
    (notNullableReceiver : input.nullableUnderlyingReceiver = false)
    (notNullableRepresentation : input.nullableUnderlyingRepresentation = false)
    (primitive : input.primitivePayloadUnbox = true) :
    readAction input = .normalizePrimitivePayload := by
  simp [readAction, valid, valueClass, notNullableReceiver, notNullableRepresentation, primitive]

theorem nullable_reference_box_is_unboxed_before_copy (input : Input)
    (valid : input.executingConstructorThis = false)
    (valueClass : input.valueClassReceiver = true)
    (notNullableReceiver : input.nullableUnderlyingReceiver = false)
    (notNullableRepresentation : input.nullableUnderlyingRepresentation = false)
    (notPrimitive : input.primitivePayloadUnbox = false)
    (referenceBacked : input.nullableReferenceBackedReceiver = true) :
    readAction input = .unboxNullableReferenceBox := by
  simp [readAction, valid, valueClass, notNullableReceiver, notNullableRepresentation,
    notPrimitive, referenceBacked]

theorem plain_value_payload_is_copied (input : Input)
    (valid : input.executingConstructorThis = false)
    (valueClass : input.valueClassReceiver = true)
    (notNullableReceiver : input.nullableUnderlyingReceiver = false)
    (notNullableRepresentation : input.nullableUnderlyingRepresentation = false)
    (notPrimitive : input.primitivePayloadUnbox = false)
    (notReferenceBacked : input.nullableReferenceBackedReceiver = false) :
    readAction input = .copyPayload := by
  simp [readAction, valid, valueClass, notNullableReceiver, notNullableRepresentation,
    notPrimitive, notReferenceBacked]

theorem zero_class_id_only_for_raw_primitive_normalization (input : Input) :
    usesZeroClassID input = true →
      readAction input = .normalizePrimitivePayload ∧ input.receiverAlreadyRawPayload = true := by
  intro usesZero
  simp [usesZeroClassID] at usesZero
  exact usesZero

theorem nullable_underlying_copy_marks_raw_payload (input : Input)
    (action : readAction input = .copyNullableUnderlyingRawPayload) :
    marksRawPayload input = true := by
  simp [marksRawPayload, action]

theorem nonnull_plain_copy_marks_raw_payload (input : Input)
    (action : readAction input = .copyPayload)
    (nonNull : input.nonNullValueClassReceiver = true) :
    marksRawPayload input = true := by
  simp [marksRawPayload, action, nonNull]

def encodeAction : ReadAction → UInt64
  | .keepRuntimeRead => 0
  | .copyNullableUnderlyingRawPayload => 1
  | .normalizePrimitivePayload => 2
  | .unboxNullableReferenceBox => 3
  | .copyPayload => 4

def encodeInput (input : Input) : UInt64 :=
  (if input.executingConstructorThis then 1 else 0) +
  (if input.valueClassReceiver then 2 else 0) +
  (if input.nullableUnderlyingReceiver then 4 else 0) +
  (if input.nullableUnderlyingRepresentation then 8 else 0) +
  (if input.primitivePayloadUnbox then 16 else 0) +
  (if input.nullableReferenceBackedReceiver then 32 else 0) +
  (if input.nonNullValueClassReceiver then 64 else 0) +
  (if input.receiverAlreadyRawPayload then 128 else 0)

def decodeInput (flags : UInt64) : Input :=
  { executingConstructorThis := flags &&& 1 != 0
    valueClassReceiver := flags &&& 2 != 0
    nullableUnderlyingReceiver := flags &&& 4 != 0
    nullableUnderlyingRepresentation := flags &&& 8 != 0
    primitivePayloadUnbox := flags &&& 16 != 0
    nullableReferenceBackedReceiver := flags &&& 32 != 0
    nonNullValueClassReceiver := flags &&& 64 != 0
    receiverAlreadyRawPayload := flags &&& 128 != 0 }

def encodePlan (input : Input) : UInt64 :=
  encodeAction (readAction input) + (if usesZeroClassID input then 8 else 0)

end ParserProofs.ValueClassReadPlan
