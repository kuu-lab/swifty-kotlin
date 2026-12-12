import ParserProofs.GeneratedEnumCodes
import ParserProofs.Annotation
import ParserProofs.Runtime.LeanBatch
import ParserProofs.Runtime.ParameterPrefixes
import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace ParserProofs.Runtime.AnnotationConstantFFI

open ParserProofs.AnnotationConstant

@[extern "kswiftk_lean_annotation_constant_read_node"]
opaque readNode (context : USize) (id : UInt32) : IO UInt64

@[extern "kswiftk_lean_annotation_constant_read_argument"]
opaque readArgument (context : USize) (id : UInt32) (index : USize) : IO UInt32

def decodeNode (word : UInt64) : Node :=
  let kindAt := fun shift => ((word >>> shift) &&& 15).toNat
  let flagAt := fun shift => ((word >>> shift) &&& 1) != 0
  let shape := (word &&& 255).toNat
  if shape == ParserProofs.GeneratedEnumCodes.annotationNodeShapeFolded then .folded
  else if shape == ParserProofs.GeneratedEnumCodes.annotationNodeShapeNameRef then
    .nameRef (kindAt 8) (kindAt 12)
  else if shape == ParserProofs.GeneratedEnumCodes.annotationNodeShapeCallableRef then
    .callableRef (flagAt 24) (kindAt 8)
  else if shape == ParserProofs.GeneratedEnumCodes.annotationNodeShapeCall then
    .call (kindAt 8) (kindAt 12) (kindAt 16) (kindAt 20)
      (flagAt 24) (flagAt 25) (word >>> 32).toNat
  else .invalid

@[export kswiftk_lean_annotation_constant_compute]
def compute (context : USize) (root : UInt32) : IO UInt64 := do
  let accepted ← isConstant
    (fun id => return decodeNode (← readNode context id))
    (fun id index => readArgument context id (USize.ofNat index)) root
  return if accepted then 1 else 0

end ParserProofs.Runtime.AnnotationConstantFFI

namespace ParserProofs.Runtime.AnnotationHead

open TypeArguments.FFI

inductive UseSiteTarget where
  | absent
  | allowed (index : Nat)
  | invalid (index : Nat)
  deriving DecidableEq, Repr

structure Head where
  nameStart : Nat
  nameEnd : Nat
  useSiteTarget : UseSiteTarget
  deriving DecidableEq, Repr

def scan (input : Input) (start : Nat) (allowUseSiteTarget : Bool) : Option Head := do
  if (input.get start).kind != .at then none else
    let first := start + 1
    let nameStart := annotationName input first
    if !(input.get nameStart).identifierLike then none else
      let target := if nameStart == first then .absent
        else if allowUseSiteTarget then .allowed first else .invalid first
      some ⟨nameStart, endOfAnnotationName input nameStart, target⟩

theorem rejectedTargetKeepsName
    (opening : (input.get start).kind = .at)
    (target : (input.get (start + 1)).useSiteTarget = true)
    (colon : (input.get (start + 1 + 1)).kind = .colon)
    (name : (input.get (start + 1 + 2)).identifierLike = true) :
    scan input start false =
      some ⟨start + 1 + 2, endOfAnnotationName input (start + 1 + 2), .invalid (start + 1)⟩ := by
  simp [scan, opening, annotationNameSkipsUseSite target colon, name]

theorem missingNameRejectsHead
    (missing : (input.get (annotationName input (start + 1))).identifierLike = false) :
    scan input start allowUseSiteTarget = none := by
  by_cases opening : (input.get start).kind = .at <;> simp [scan, opening, missing]

@[extern "kswiftk_lean_emit_annotation_head"]
opaque emitHead (context nameStart nameEnd targetIndex invalidTargetIndex : USize) : IO Unit

@[export kswiftk_lean_annotation_head]
def scanFrom (context count start : USize) (allowUseSiteTarget : UInt8) : IO UInt64 := do
  if let some head := scan (callbackInput context count) start.toNat (allowUseSiteTarget != 0) then
    let (target, invalidTarget) := match head.useSiteTarget with
      | .absent => (0, 0)
      | .allowed index => (index.toUSize, 0)
      | .invalid index => (0, index.toUSize)
    emitHead context head.nameStart.toUSize head.nameEnd.toUSize target invalidTarget
  return 0

end ParserProofs.Runtime.AnnotationHead

namespace ParserProofs.Runtime.AnnotationMemberType

open ParserProofs.AnnotationMemberType

structure ScanInput where
  bytes : ByteArray
  nodeCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.AnnotationMemberType.run
def run (input : ScanInput) : ScanResult :=
  let legal := isLegal input.bytes.toList input.nodeCount.toNat
  ⟨#[if legal then 1 else 0]⟩

end ParserProofs.Runtime.AnnotationMemberType

namespace ParserProofs.Runtime.AnnotationRetentionFFI

open ParserProofs.AnnotationRetention
open ParserProofs.Runtime.LeanBatch

private def readSpelling (context : USize) (offset size : Nat) : IO (Spelling × Nat) := do
  let count := (← read context offset.toUSize).toNat
  let start := offset + 1
  let endOffset := start + count
  if endOffset > size then throw (IO.userError "invalid retention spelling length")
  let mut chars := #[]
  for index in [start:endOffset] do
    let word ← read context index.toUSize
    chars := chars.push word.toUInt32
  return (chars.toList, endOffset)

-- Input: the argument spelling, an import count, and each visible name and path.
-- A spelling is its scalar count and scalar words (flags: 0x200000 protects
-- punctuation within graphemes, 0x400000 marks Foundation whitespace).
-- Output: retention kind, prefix length through the first '=', and replacement bytes.
@[export kswiftk_lean_annotation_retention_compute]
def run (context count : USize) : IO Unit := do
  let size := count.toNat
  let (argument, afterArgument) ← readSpelling context 0 size
  let importCount := (← read context afterArgument.toUSize).toNat
  let mut offset := afterArgument + 1
  let mut imports := #[]
  for _ in [:importCount] do
    let (visibleName, afterName) ← readSpelling context offset size
    let pathCount := (← read context afterName.toUSize).toNat
    offset := afterName + 1
    let mut path := #[]
    for _ in [:pathCount] do
      let (component, nextOffset) ← readSpelling context offset size
      path := path.push component
      offset := nextOffset
    imports := imports.push (EntryImport.mk visibleName path.toList)
  if offset != size then throw (IO.userError "unexpected retention input")
  let result := decide argument imports.toList
  let kind := match result.kind with
    | .runtime => 0
    | .source => 1
    | .binary => 2
  append context kind
  append context (UInt64.ofNat result.prefixLength)
  if let some replacement := result.replacement then
    for byte in replacement.toUTF8 do
      append context byte.toUInt64

end ParserProofs.Runtime.AnnotationRetentionFFI

/-!
Word binding for annotation string literal delimiter stripping (KUU-4979).
Input: literal bytes plus a provenance flag (0 = canonical, 1 = legacy
annotation tokens). Output words: `[found, isRaw, start, stop]`; when `found`
is 0 the literal is malformed for its provenance.
-/

namespace ParserProofs.Runtime.AnnotationStringLiteral

open ParserProofs.AnnotationStringLiteral

structure ScanInput where
  bytes : ByteArray
  legacy : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.AnnotationStringLiteral.run
def run (input : ScanInput) : ScanResult :=
  match extract input.bytes.toList (input.legacy != 0) with
  | some extraction =>
    ⟨#[1, if extraction.isRaw then 1 else 0, UInt64.ofNat extraction.start, UInt64.ofNat extraction.stop]⟩
  | none => ⟨#[0, 0, 0, 0]⟩

end ParserProofs.Runtime.AnnotationStringLiteral

namespace ParserProofs.Runtime.AnnotationSymbolResolutionFFI

open ParserProofs.AnnotationSymbolResolution

@[extern "kswiftk_lean_annotation_symbol_query"]
private opaque query (context : USize) (operation : UInt8) (index depth : USize) : IO UInt64

private def missing : UInt64 := 18446744073709551614

private def lookup (context : USize) (probe : Probe) : IO (Option UInt64) := do
  let result ← match probe with
    | .lexical owner depth => query context 3 (USize.ofNat owner) (USize.ofNat depth)
    | .explicitImport index => query context 4 (USize.ofNat index) 0
    | .samePackage => query context 5 0 0
    | .importedMember index => query context 6 (USize.ofNat index) 0
    | .qualifiedWildcardMember index => query context 7 (USize.ofNat index) 0
    | .absolute => query context 8 0 0
    | .defaultImport index => query context 9 (USize.ofNat index) 0
    | .globalShortName => query context 10 0 0
  return if result == missing then none else some result

@[export kswiftk_lean_annotation_symbol_resolve]
def resolveAt (context packageDepth ownerCount importCount : USize)
    (qualified allowGlobalShortName : Bool) : IO UInt64 := do
  let result ← resolve {
    packageDepth := packageDepth.toNat
    ownerCount := ownerCount.toNat
    importCount := importCount.toNat
    qualified
    allowGlobalShortName
    ownerDepth := fun index => return (← query context 0 (USize.ofNat index) 0).toNat
    importHeader := fun index => do
      let flags ← query context 1 (USize.ofNat index) 0
      return { matchesName := flags &&& 1 != 0, isWildcard := flags &&& 2 != 0 }
    defaultImportCount := fun _ => return (← query context 2 0 0).toNat
    lookup := lookup context
  }
  return result.getD missing

end ParserProofs.Runtime.AnnotationSymbolResolutionFFI

/-
Byte-array annotation type-argument classification for the generated word binding.
-/


namespace ParserProofs.Runtime.AnnotationTypeArgumentPlan

def rowWidth : Nat := 20

structure ScanInput where
  bytes : ByteArray
  constructorKind : UInt64
  aliasParameterCount : UInt64
  nominalParameterCount : UInt64
  lessThanStart : UInt64
  lessThanEnd : UInt64
  argumentCount : UInt64

structure ScanResult where
  words : Array UInt64

def byteAt (bytes : ByteArray) (index : Nat) : Nat :=
  (bytes.data.getD index 0).toNat

def wordAt (bytes : ByteArray) (index : Nat) : Nat := Id.run do
  let mut result := 0
  for byteIndex in [0:8] do
    result := result + byteAt bytes (index + byteIndex) * 2 ^ (byteIndex * 8)
  return result

def decodeArgument (bytes : ByteArray) (row : Nat) : ParserProofs.AnnotationTypeArgumentPlan.ArgumentInput :=
  let offset := row * rowWidth
  { variance := byteAt bytes offset
    bodyState := byteAt bytes (offset + 1)
    singleStar := byteAt bytes (offset + 2) != 0
    hasRange := byteAt bytes (offset + 3) != 0
    rangeStart := wordAt bytes (offset + 4)
    rangeEnd := wordAt bytes (offset + 12) }

def decodeArguments (bytes : ByteArray) (count : Nat) : List ParserProofs.AnnotationTypeArgumentPlan.ArgumentInput := Id.run do
  let mut reversed := []
  for row in [0:count] do
    reversed := decodeArgument bytes row :: reversed
  return reversed.reverse

def encodeDecision (decision : ParserProofs.AnnotationTypeArgumentPlan.ArgumentDecision) : List UInt64 :=
  [UInt64.ofNat decision.action, UInt64.ofNat (if decision.hasRange then 1 else 0),
    UInt64.ofNat decision.rangeStart, UInt64.ofNat decision.rangeEnd]

-- @describe word ParserProofs.Runtime.AnnotationTypeArgumentPlan.run
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  let count := input.argumentCount.toNat
  if bytes.size != count * rowWidth || input.constructorKind > 1 then
    ⟨#[]⟩
  else
    let plan := ParserProofs.AnnotationTypeArgumentPlan.plan {
      constructorKind := input.constructorKind.toNat
      aliasParameterCount := input.aliasParameterCount.toNat
      nominalParameterCount := input.nominalParameterCount.toNat
      lessThanStart := input.lessThanStart.toNat
      lessThanEnd := input.lessThanEnd.toNat
      arguments := decodeArguments bytes count
    }
    let header := [UInt64.ofNat plan.expectedCount,
      UInt64.ofNat (if plan.hasArityMismatch then 1 else 0),
      UInt64.ofNat plan.lessThanStart, UInt64.ofNat plan.lessThanEnd,
      UInt64.ofNat plan.arguments.length]
    let body := plan.arguments.flatMap encodeDecision
    ⟨(header ++ body).toArray⟩

end ParserProofs.Runtime.AnnotationTypeArgumentPlan

namespace TypeArguments.FFI

def annotationTypeArgumentEnd (input : Input) (index angles : Nat) (groups : GroupDepth) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if groups.isNested then
      annotationTypeArgumentEnd input (index + 1) angles (groups.step kind) fuel
    else match kind with
      | .openAngle => annotationTypeArgumentEnd input (index + 1) (angles + 1) groups fuel
      | .closeAngle => annotationTypeArgumentEnd input (index + 1) (angles - 1) groups fuel
      | .comma =>
        if angles == 0 then index
        else annotationTypeArgumentEnd input (index + 1) angles groups fuel
      | _ => annotationTypeArgumentEnd input (index + 1) angles (groups.step kind) fuel

theorem annotationTypeArgumentStopsAtTopLevelComma
    (comma : (input.get index).kind = .comma) (outer : groups.isNested = false) :
    annotationTypeArgumentEnd input index 0 groups (fuel + 1) = index := by
  simp [annotationTypeArgumentEnd, comma, outer]

theorem annotationTypeArgumentIgnoresAnglesInExpressionGroups
    (nested : groups.isNested = true)
    (angle : (input.get index).kind = .openAngle ∨ (input.get index).kind = .closeAngle) :
    annotationTypeArgumentEnd input index angles groups (fuel + 1) =
      annotationTypeArgumentEnd input (index + 1) angles groups fuel := by
  rcases angle with opening | closing
  · simp [annotationTypeArgumentEnd, opening, nested, GroupDepth.step]
  · simp [annotationTypeArgumentEnd, closing, nested, GroupDepth.step]

@[export kswiftk_lean_annotation_type_argument_end]
def annotationTypeArgumentEndFrom (context count start : USize) : IO UInt64 :=
  let input := callbackInput context count
  pure (annotationTypeArgumentEnd input start.toNat 0 {} (input.count - start.toNat)).toUInt64

end TypeArguments.FFI

/-
Record-shaped annotation use-site target routing for the generated scalar binding.
-/


namespace ParserProofs.Runtime.AnnotationUseSiteTarget

open ParserProofs.AnnotationUseSiteTarget

structure Input where
  category : UInt8
  target : UInt8

structure Result where
  site : UInt8

def decodeCategory : UInt8 → Option Category
  | code =>
    if code.toNat == ParserProofs.GeneratedEnumCodes.annotationDeclCategoryClassLike then some .classLike
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationDeclCategoryFunction then some .function
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationDeclCategoryProperty then some .property
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationDeclCategoryTypeAlias then some .typeAlias
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationDeclCategoryEnumEntry then some .enumEntry
    else none

def decodeTarget : UInt8 → Target
  | code =>
    if code.toNat == ParserProofs.GeneratedEnumCodes.annotationUseSiteTargetProperty then .property
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationUseSiteTargetField then .field
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationUseSiteTargetDelegate then .delegate
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationUseSiteTargetGetter then .get
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationUseSiteTargetSetter then .set
    else if code.toNat == ParserProofs.GeneratedEnumCodes.annotationUseSiteTargetReceiver then .receiver
    else .unsupported

def encodeSite : Option Site → UInt8
  | none => 0
  | some .property => UInt8.ofNat ParserProofs.GeneratedEnumCodes.annotationUseSiteProperty
  | some .field => UInt8.ofNat ParserProofs.GeneratedEnumCodes.annotationUseSiteField
  | some .delegate => UInt8.ofNat ParserProofs.GeneratedEnumCodes.annotationUseSiteDelegate
  | some .getter => UInt8.ofNat ParserProofs.GeneratedEnumCodes.annotationUseSiteGetter
  | some .setter => UInt8.ofNat ParserProofs.GeneratedEnumCodes.annotationUseSiteSetter
  | some .extensionReceiver => UInt8.ofNat ParserProofs.GeneratedEnumCodes.annotationUseSiteExtensionReceiver

-- @describe scalar ParserProofs.Runtime.AnnotationUseSiteTarget.run
def run (input : Input) : Result :=
  match decodeCategory input.category with
  | some category => ⟨encodeSite (resolve category (decodeTarget input.target))⟩
  | none => ⟨255⟩

end ParserProofs.Runtime.AnnotationUseSiteTarget
