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
  else
    match lookupBasenameNominal row.basenameNominals (lastPathComponent file.path) with
    | none => none
    | some nominal => some ⟨[nominal], ownerBasenameNominal⟩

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
      (!row.bundledStdlibOnly || file.isBundledStdlib) && file.hasFileScope then
    match selectTargets row file with
    | none => none
    | some selection =>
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
    match findBasenameNominalIndexFrom row.basenameNominals basename 0 with
    | some index => some ⟨fileIndex, index⟩
    | none => none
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
  native_decide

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
  native_decide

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
  native_decide

theorem basename_nominal_uses_last_nonempty_path_component_instance :
    lastPathComponent (utf8 "__bundled_kotlin/collections/Set.kt") = utf8 "Set.kt" ∧
    lastPathComponent (utf8 "__bundled_kotlin/collections/Set.kt/") = utf8 "Set.kt" ∧
    lastPathComponent (utf8 "__bundled_kotlin//Set.kt") = utf8 "Set.kt" := by
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

theorem shell_order_is_preserved_and_type_parameter_is_first_only_instance :
    shellActions { baseRow with
      shells := [utf8 "Array", utf8 "IntArray", utf8 "UIntArray"]
      firstShellTypeParameter := some (utf8 "T") } = [
      ⟨0, true⟩, ⟨1, false⟩, ⟨2, false⟩
    ] := by
  native_decide

theorem shells_are_planned_even_when_sweep_has_a_skip_query_instance :
    plan [
      { baseRow with
        skipSweepIfDefined := [utf8 "java", utf8 "util", utf8 "Locale"]
        shells := [utf8 "Locale"] }
    ] [] = [
      ⟨true, [], [], [⟨0, false⟩]⟩
    ] := by
  native_decide

end ParserProofs.BundledPredeclare
