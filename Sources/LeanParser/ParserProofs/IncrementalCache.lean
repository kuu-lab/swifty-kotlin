import ParserProofs.CoroutineReachability

namespace ParserProofs.CLIArguments

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def readU64 (bytes : List UInt8) (pos : Nat) : Nat :=
  (List.range 8).foldl (fun acc index =>
    acc + (bytes.getD (pos + index) 0).toNat * 256 ^ index) 0

def writeU64 (value : Nat) : List UInt8 :=
  (List.range 8).map fun index => UInt8.ofNat ((value / 256 ^ index) % 256)

def slice (bytes : List UInt8) (start count : Nat) : List UInt8 :=
  (bytes.drop start).take count

def appendU64 (bytes : List UInt8) (value : Nat) : List UInt8 :=
  bytes ++ writeU64 value

def appendFrame (bytes payload : List UInt8) : List UInt8 :=
  appendU64 bytes payload.length ++ payload

/-- An argument count followed by length-prefixed UTF-8 arguments. -/
private def parseFrames (bytes : List UInt8) (acc : List (List UInt8)) :
    Nat → Option (List (List UInt8))
  | 0 => if bytes.isEmpty then some acc.reverse else none
  | remaining + 1 =>
    let header := bytes.take 8
    if header.length != 8 then none else
      let length := readU64 header 0
      let contents := bytes.drop 8
      let argument := contents.take length
      if argument.length != length then none else
        parseFrames (contents.drop length) (argument :: acc) remaining

def parseInput (bytes : List UInt8) : Option (List (List UInt8)) :=
  let header := bytes.take 8
  if header.length != 8 then none else
    parseFrames (bytes.drop 8) [] (readU64 header 0)

def encodeInput (flags : List (List UInt8)) : List UInt8 :=
  flags.foldl (fun acc flag => appendFrame acc flag) (writeU64 flags.length)

end ParserProofs.CLIArguments

namespace ParserProofs.DeclarationHashRanges

structure Body where
  start : Int
  stop : Int
  isExpression : Bool

structure Declaration where
  start : Int
  stop : Int
  body : Option Body := none
  isScriptEntryPoint : Bool := false
  isInline : Bool := false
  hasReturnType : Bool := false

structure Span where
  start : Nat
  stop : Nat
  deriving BEq, Repr

structure Plan where
  whole : Span
  body : Span
  signaturePrefix : Span
  signatureSuffix : Span
  appendBodyToSignature : Bool
  deriving BEq, Repr

def span (length : Nat) (start stop : Int) : Span :=
  let lower := min start.toNat length
  ⟨lower, max lower (min stop.toNat length)⟩

def plan (length : Nat) (previousEnd : Int) (decl : Declaration) : Plan :=
  let gapStart := min previousEnd decl.start
  let whole := span length gapStart decl.stop
  let full : Plan := ⟨whole, whole, whole, span length decl.stop decl.stop, false⟩
  match decl.body with
  | none => full
  | some body =>
    if decl.isScriptEntryPoint || body.start < gapStart || decl.stop < body.stop then full
    else
      ⟨whole, span length body.start body.stop, span length gapStart body.start,
        span length body.stop decl.stop, decl.isInline || (body.isExpression && !decl.hasReturnType)⟩

def plans (length : Nat) (declarations : Array Declaration) : Array Plan := Id.run do
  let mut previousEnd : Int := 0
  let mut result := #[]
  for decl in declarations do
    result := result.push (plan length previousEnd decl)
    previousEnd := max previousEnd decl.stop
  return result

def Span.within (length : Nat) (s : Span) : Prop :=
  s.start ≤ s.stop ∧ s.stop ≤ length

theorem span_within (length : Nat) (start stop : Int) :
    (span length start stop).within length := by
  unfold span Span.within
  exact ⟨Nat.le_max_left .., Nat.max_le.mpr ⟨Nat.min_le_right .., Nat.min_le_right ..⟩⟩

theorem plan_within (length : Nat) (previousEnd : Int) (decl : Declaration) :
    let p := plan length previousEnd decl
    p.whole.within length ∧ p.body.within length ∧
      p.signaturePrefix.within length ∧ p.signatureSuffix.within length := by
  simp only [plan]
  split
  · exact ⟨span_within .., span_within .., span_within .., span_within ..⟩
  · split <;> exact ⟨span_within .., span_within .., span_within .., span_within ..⟩

end ParserProofs.DeclarationHashRanges

namespace ParserProofs.DeclarationInvalidation

structure DIUnit where
  present : Bool
  signatureHash : Nat
  bodyHash : Nat
  references : List Nat

def diAbsent : DIUnit := { present := false, signatureHash := 0, bodyHash := 0, references := [] }

private def diUnitAt (units : Array DIUnit) (id : Nat) : DIUnit :=
  (units[id]?).getD diAbsent

private def diDepends (units : Array DIUnit) (dependent reference : Nat) : Bool :=
  let unit := diUnitAt units dependent
  unit.present && reference ∈ unit.references

private def diSignatureChanged (current previous : Array DIUnit) (id : Nat) : Bool :=
  let newUnit := diUnitAt current id
  let oldUnit := diUnitAt previous id
  newUnit.present && oldUnit.present && newUnit.signatureHash != oldUnit.signatureHash

private def diSelfInvalidated (current previous : Array DIUnit) (id : Nat) : Bool :=
  let newUnit := diUnitAt current id
  let oldUnit := diUnitAt previous id
  newUnit.present &&
    (!oldUnit.present ||
      newUnit.bodyHash != oldUnit.bodyHash ||
      newUnit.references != oldUnit.references ||
      newUnit.signatureHash != oldUnit.signatureHash)

private def diDependentOfSignatureChange (current previous : Array DIUnit) (id : Nat) : Bool :=
  (List.range current.size).any fun target =>
    diSignatureChanged current previous target &&
      (diDepends current id target || diDepends previous id target)

private def diDependentOfDeletion (current previous : Array DIUnit) (id : Nat) : Bool :=
  (List.range previous.size).any fun target =>
    let newUnit := diUnitAt current target
    let oldUnit := diUnitAt previous target
    oldUnit.present && !newUnit.present && diDepends previous id target

/-- Boolean form of the legacy invalidation union. References are canonical sorted
ID lists, so list equality is set equality at the Swift boundary. -/
def diInvalid (current previous : Array DIUnit) (id : Nat) : Bool :=
  (diUnitAt current id).present &&
    (diSelfInvalidated current previous id ||
      diDependentOfSignatureChange current previous id ||
      diDependentOfDeletion current previous id)

/-- Propositional form of the legacy union: the declaration itself changed or
was added, or it is a current direct dependent of a signature change or a
removal. -/
def diInvalidSpec (current previous : Array DIUnit) (id : Nat) : Prop :=
  (diUnitAt current id).present ∧
    ((diSelfInvalidated current previous id = true ∨
      diDependentOfSignatureChange current previous id = true) ∨
      diDependentOfDeletion current previous id = true)

theorem diInvalid_true_iff_spec {current previous : Array DIUnit} {id : Nat} :
    diInvalid current previous id = true ↔ diInvalidSpec current previous id := by
  simp [diInvalid, diInvalidSpec]

/-- Current declaration IDs invalidated when moving from `previous` to `current`.
The result is the current-ID range filtered by the union predicate. -/
def diInvalidated (current previous : Array DIUnit) : List Nat :=
  (List.range current.size).filter fun id => diInvalid current previous id

theorem mem_diInvalidated {current previous : Array DIUnit} {id : Nat} :
    id ∈ diInvalidated current previous ↔ id < current.size ∧ diInvalid current previous id = true := by
  simp [diInvalidated]

theorem diInvalidated_sorted (current previous : Array DIUnit) :
    (diInvalidated current previous).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

end ParserProofs.DeclarationInvalidation

set_option warningAsError true

namespace ParserProofs.DeclarationReferenceEdges

/-- Strings are interned by the Swift transport layer; only equality matters here. -/
structure DGDecl where
  id : Nat
  name : Nat
  identifiers : List Nat
  deriving DecidableEq

def dgContains (values : List Nat) (needle : Nat) : Bool :=
  values.any (· == needle)

def dgReferenceTargets (declarations : List DGDecl) (conventions : List Nat) (source : DGDecl) : List DGDecl :=
  declarations.filter fun target =>
    target.id != source.id &&
      (dgContains source.identifiers target.name || dgContains conventions target.name)

def dgReferencesFor (declarations : List DGDecl) (conventions : List Nat) (source : DGDecl) : List Nat :=
  (dgReferenceTargets declarations conventions source).map DGDecl.id

theorem dgReferenceTargets_membership
    (declarations : List DGDecl) (conventions : List Nat) (source target : DGDecl) :
    target ∈ dgReferenceTargets declarations conventions source ↔
      target ∈ declarations ∧
        target.id != source.id ∧
          (dgContains source.identifiers target.name || dgContains conventions target.name) = true := by
  simp [dgReferenceTargets]

def dgBuild (declarations : List DGDecl) (conventions : List Nat) : List (List Nat) :=
  declarations.map fun source => dgReferencesFor declarations conventions source

private def dgDecl (id name : Nat) (identifiers : List Nat) : DGDecl := ⟨id, name, identifiers⟩

theorem dgReference_edges_include_overloads_and_conventions_but_not_self_or_unknown :
    dgBuild
      [dgDecl 1 10 [10], dgDecl 2 10 [10, 30], dgDecl 3 20 [], dgDecl 4 30 [], dgDecl 5 99 []]
      [20]
    =
      [[2, 3], [1, 3, 4], [], [3], [3]] := by
  native_decide

theorem dgReference_edges_do_not_depend_on_declaration_input_order :
    dgReferencesFor [dgDecl 1 10 [], dgDecl 2 10 [], dgDecl 3 20 []] [20] (dgDecl 1 10 []) =
      dgReferencesFor [dgDecl 3 20 [], dgDecl 2 10 [], dgDecl 1 10 []] [20] (dgDecl 1 10 []) := by
  native_decide

end ParserProofs.DeclarationReferenceEdges

namespace ParserProofs.DependencyRecompilation

open ParserProofs.CoroutineReachability (Graph Reachable blockOrder mem_blockOrder)

structure DGFile where
  provided : List Nat
  depended : List Nat
  package : Option Nat
  wildcards : List Nat

def dgFileNode (file : Nat) : Nat := file + 1

def dgSymbolNode (fileCount symbol : Nat) : Nat := 1 + fileCount + symbol

def dgPackageNode (fileCount symbolCount package : Nat) : Nat :=
  1 + fileCount + symbolCount + package

def dgNodeCount (fileCount symbolCount packageCount : Nat) : Nat :=
  1 + fileCount + symbolCount + packageCount

private def dgFilesUsingWildcard (files : Array DGFile) (allFiles : Array Nat) (package : Nat) : List Nat :=
  allFiles.toList.filterMap fun file =>
    if package ∈ (files[file]?.map DGFile.wildcards).getD [] then
      some (dgFileNode file)
    else
      none

private def dgFilesDependingOnSymbol (files : Array DGFile) (allFiles : Array Nat) (symbol : Nat) : List Nat :=
  allFiles.toList.filterMap fun file =>
    if symbol ∈ (files[file]?.map DGFile.depended).getD [] then
      some (dgFileNode file)
    else
      none

private def dgFileEdges (files : Array DGFile) (symbolCount file : Nat) : List Nat :=
  match files[file]? with
  | none => []
  | some record =>
    record.provided.map (dgSymbolNode files.size) ++
      (match record.package with
       | some package => [dgPackageNode files.size symbolCount package]
       | none => [])

private def dgRow (files : Array DGFile) (symbolCount packageCount : Nat)
    (changed : List Nat) (allFiles : Array Nat) (node : Nat) : List Nat :=
  let fileCount := files.size
  if node == 0 then
    changed.map dgFileNode ++ dgFilesUsingWildcard files allFiles 0
  else if node <= fileCount then
    dgFileEdges files symbolCount (node - 1)
  else if node < 1 + fileCount + symbolCount then
    dgFilesDependingOnSymbol files allFiles (node - (1 + fileCount))
  else if node < dgNodeCount fileCount symbolCount packageCount then
    dgFilesUsingWildcard files allFiles (node - (1 + fileCount + symbolCount))
  else
    []

/-- Dependency graph used for recompilation closure. Node 0 is the artificial
root; file, symbol and package nodes follow in that order. Empty-package
wildcard users are root successors, matching the legacy Swift seeding rule. -/
def dgGraph (files : Array DGFile) (symbolCount packageCount : Nat)
    (changed : List Nat) (allFiles : Array Nat) : Graph :=
  let nodeCount := dgNodeCount files.size symbolCount packageCount
  ((List.range nodeCount).map fun node =>
    dgRow files symbolCount packageCount changed allFiles node).toArray

/-- Returns positions in `allFiles`, preserving its order. `allFiles` contains
file-node indices in the union file table; changed files missing from it still
seed the graph through the root but cannot appear in the result. -/
def dgAffectedPositions (files : Array DGFile) (symbolCount packageCount : Nat)
    (changed : List Nat) (allFiles : Array Nat) : List Nat :=
  match changed with
  | [] => []
  | _ =>
    let graph := dgGraph files symbolCount packageCount changed allFiles
    let reachable := blockOrder graph
    (List.range allFiles.size).filter fun position =>
      dgFileNode ((allFiles[position]?).getD 0) ∈ reachable

theorem dgAffectedPositions_empty (files : Array DGFile) (symbolCount packageCount : Nat)
    (allFiles : Array Nat) :
    dgAffectedPositions files symbolCount packageCount [] allFiles = [] := rfl

theorem mem_dgAffectedPositions {files : Array DGFile} {symbolCount packageCount : Nat}
    {changed : List Nat} {allFiles : Array Nat} {position : Nat} (nonempty : changed ≠ []) :
    position ∈ dgAffectedPositions files symbolCount packageCount changed allFiles ↔
      position < allFiles.size ∧
        Reachable (dgGraph files symbolCount packageCount changed allFiles)
          (dgFileNode ((allFiles[position]?).getD 0)) := by
  cases changed with
  | nil => contradiction
  | cons head tail =>
    simp [dgAffectedPositions, mem_blockOrder]

theorem dgAffectedPositions_sorted (files : Array DGFile) (symbolCount packageCount : Nat)
    (changed : List Nat) (allFiles : Array Nat) :
    (dgAffectedPositions files symbolCount packageCount changed allFiles).Pairwise (· < ·) := by
  simp only [dgAffectedPositions]
  split
  · simp
  · exact List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

end ParserProofs.DependencyRecompilation

namespace ParserProofs.WatchIncremental

open ParserProofs.CLIArguments (asciiBytes)

private def isDirectFlag (arg : List UInt8) : Bool :=
  arg == asciiBytes "--incremental" ||
  arg == asciiBytes "--incremental-cache" ||
  arg == asciiBytes "--no-incremental"

private def isFrontendFlag (arg : List UInt8) : Bool :=
  arg == asciiBytes "incremental" || arg == asciiBytes "no-incremental"

def explicitlyConfigured : List (List UInt8) → Bool
  | [] => false
  | arg :: rest =>
    isDirectFlag arg ||
    (arg == asciiBytes "-Xfrontend" && rest.head?.any isFrontendFlag) ||
    explicitlyConfigured rest

def shouldAppend (isJVM : Bool) (args : List (List UInt8)) : Bool :=
  !isJVM && !explicitlyConfigured args

theorem jvm_never_appends (args : List (List UInt8)) : shouldAppend true args = false := rfl

theorem explicit_configuration_prevents_append (isJVM : Bool) (args : List (List UInt8))
    (configured : explicitlyConfigured args = true) : shouldAppend isJVM args = false := by
  simp [shouldAppend, configured]

end ParserProofs.WatchIncremental
