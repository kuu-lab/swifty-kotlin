import ParserProofs.TypeVarianceBounds
import ParserProofs.Runtime.LeanBatch
import Std.Data.HashSet

set_option warningAsError true

/- Original module: AliasParameterVariance. -/

namespace ParserProofs.Runtime.AliasParameterVariance

open ParserProofs.AliasParameterVariance

@[extern "kswiftk_lean_alias_parameter_load"]
opaque loadNode (context : USize) (type : UInt32) : IO UInt64

@[extern "kswiftk_lean_alias_parameter_read_child"]
opaque readChild (context index : USize) : IO UInt64

private def decodeEdge (word : UInt64) : Edge :=
  let type := word.toNat.toUInt32
  match word >>> 32 with
  | 0 => .child type .invariant
  | 1 => .child type .out
  | 2 => .child type .input
  | _ => .star

private def load (context : USize) (type : UInt32) : IO Node := do
  let header ← loadNode context type
  if header >>> 63 != 0 then
    return .parameter header.toNat.toUInt32
  let mut edges := []
  for index in [0:header.toNat] do
    let word ← readChild context index.toUSize
    edges := decodeEdge word :: edges
  return .branches edges.reverse

@[export kswiftk_lean_alias_parameter_variance_compute]
def compute (context : USize) (root parameter : UInt32) (maxDepth : UInt64) : IO UInt64 := do
  let mask ← positions (load context) parameter (maxDepth.toNat + 1) .out root
  return declaredVarianceTag mask

end ParserProofs.Runtime.AliasParameterVariance

/- Original module: CaptureVariance. -/

/-
Record-shaped capture-variance composition for the generated scalar binding.
-/

namespace ParserProofs.Runtime.CaptureVariance

structure ComposeInput where
  outer : ParserProofs.CaptureVariance
  inner : ParserProofs.CaptureVariance

structure ComposeResult where
  variance : ParserProofs.CaptureVariance

/-- Legacy tag decoding: 1 is out, 2 is in, everything else (including the
    legacy invalid 3) is invariant. -/
def decodeTag (tag : UInt8) : ParserProofs.CaptureVariance :=
  match tag.toNat with
  | 1 => .out
  | 2 => .input
  | _ => .invariant

-- @describe scalar ParserProofs.Runtime.CaptureVariance.run
def run (input : ComposeInput) : ComposeResult :=
  ⟨ParserProofs.composeVariance input.outer input.inner⟩

end ParserProofs.Runtime.CaptureVariance

/- Original module: CapturedUpperBound. -/

namespace ParserProofs.Runtime.CapturedUpperBound

open ParserProofs (CaptureVariance composeVariance)
open ParserProofs.CapturedUpperBound (Frame)

/-- The root is implicit. Tags 0–2 open a child with its edge variance, tag 3 opens
    an invalid projection, tag 4 records a parameter occurrence, and tag 5 closes a child. -/
def evaluate (bytes : ByteArray) (position : CaptureVariance) : Option Bool := do
  let mut current : Frame := { position }
  let mut parents : List Frame := []
  for tag in bytes do
    match tag.toNat with
    | 0 | 1 | 2 | 3 =>
      let edge :=
        if tag == 3 then .out else ParserProofs.Runtime.CaptureVariance.decodeTag tag
      parents := current :: parents
      current := { position := composeVariance current.position edge, invalidProjection := tag == 3 }
    | 4 => current := current.recordOccurrence
    | 5 =>
      let parent :: rest := parents | none
      current := parent.includeChild current
      parents := rest
    | _ => none
  if parents.isEmpty then some current.canApproximate else none

private def evaluateCode (bytes : ByteArray) (position : UInt8) : UInt8 :=
  match evaluate bytes (ParserProofs.Runtime.CaptureVariance.decodeTag position) with
  | some true => 1
  | some false => 0
  | none => 2

structure ScanInput where
  bytes : ByteArray
  position : UInt8

structure ScanResult where
  code : UInt8

-- @describe word ParserProofs.Runtime.CapturedUpperBound.run
def run (input : ScanInput) : ScanResult :=
  ⟨evaluateCode input.bytes input.position⟩

end ParserProofs.Runtime.CapturedUpperBound

/- Original module: ConflictingClassUpperBounds. -/

namespace ParserProofs.Runtime.ConflictingClassUpperBounds

open ParserProofs.ConflictingClassUpperBounds

@[extern "kswiftk_lean_class_upper_bound_kind"]
opaque boundKind (context index : USize) : IO UInt8

@[extern "kswiftk_lean_class_upper_bound_is_subtype"]
opaque isSubtype (context left right : USize) : IO Bool

@[extern "kswiftk_lean_emit_conflicting_class_upper_bounds"]
opaque emitConflict (context left right : USize) : IO Unit

private def decodeKind : UInt8 → BoundKind
  | 1 => .primitive
  | 2 => .stringStruct
  | 3 => .classType
  | 4 => .interfaceType
  | _ => .other

@[export kswiftk_lean_conflicting_class_upper_bounds]
def run (context count : USize) : IO Unit := do
  let conflict ← firstConflict count.toNat
    (fun index => return decodeKind (← boundKind context (USize.ofNat index)))
    (fun left right => isSubtype context (USize.ofNat left) (USize.ofNat right))
  if let some (left, right) := conflict then
    emitConflict context (USize.ofNat left) (USize.ofNat right)

end ParserProofs.Runtime.ConflictingClassUpperBounds

/- Original module: LiftedTypeArgumentSubstitutionFFI. -/

namespace ParserProofs.Runtime.LiftedTypeArgumentSubstitutionFFI

open LiftedTypeArgumentSubstitution

private def readVariables (context : USize) (stop : Nat) : IO (List (Option UInt32)) := do
  let mut cells := []
  for index in [1:stop] do
    let cell ← LeanBatch.read context index.toUSize
    if cell == UInt64.ofNat (UInt64.size - 1) then
      cells := none :: cells
    else if cell.toNat < UInt32.size then
      cells := some cell.toUInt32 :: cells
    else
      throw (IO.userError "Invalid lifted type argument substitution variable")
  return cells.reverse

private def decodeArgument (cell : UInt64) : IO Argument :=
  match (cell >>> 32).toNat with
  | 0 => pure (.invariant cell.toUInt32)
  | 1 => pure (.out cell.toUInt32)
  | 2 => pure (.«in» cell.toUInt32)
  | 3 => pure .star
  | _ => throw (IO.userError "Invalid lifted type argument projection")

@[export kswiftk_lean_lifted_type_argument_substitution_compute]
def compute (context inputCount : USize) : IO Unit := do
  let variableCount := (← LeanBatch.read context 0).toNat
  let argumentStart := 1 + variableCount
  if argumentStart > inputCount.toNat then
    throw (IO.userError "Truncated lifted type argument substitution variables")
  let variables ← readVariables context argumentStart
  let mut arguments := []
  for index in [argumentStart:inputCount.toNat] do
    let argument ← decodeArgument (← LeanBatch.read context index.toUSize)
    arguments := argument :: arguments
  for (typeVar, type) in substitutions variables arguments.reverse do
    LeanBatch.append context typeVar.toUInt64
    LeanBatch.append context type.toUInt64

end ParserProofs.Runtime.LiftedTypeArgumentSubstitutionFFI

/- Original module: MethodTypeParameterBounds. -/

namespace ParserProofs.Runtime.MethodTypeParameterBounds

open ParserProofs.MethodTypeParameterBounds

structure ScanInput where
  words : Array UInt64
  binderCount : UInt64
  classBinderCount : UInt64
  defaultBound : UInt64

structure ScanResult where
  valid : Bool
  bounds : Array UInt64

-- Input rows are [declared count, stored count, declared IDs..., stored IDs...].
-- Output rows are [bound count, bound IDs...], one per method binder.
-- @describe word ParserProofs.Runtime.MethodTypeParameterBounds.run
def run (input : ScanInput) : ScanResult := Id.run do
  let words := input.words
  let binderCount := input.binderCount.toNat
  if binderCount > words.size / 2 then return ⟨false, #[]⟩
  let mut cursor := 0
  let mut output := #[]
  for binder in [0:binderCount] do
    if cursor + 2 > words.size then return ⟨false, #[]⟩
    let declaredStart := cursor + 2
    let storedStart := declaredStart + (words.getD cursor 0).toNat
    let rowEnd := storedStart + (words.getD (cursor + 1) 0).toNat
    if rowEnd > words.size then return ⟨false, #[]⟩
    if binder >= input.classBinderCount.toNat then
      let declared := words.extract declaredStart storedStart
      let stored := words.extract storedStart rowEnd
      let mut declaredSet : Std.HashSet UInt64 := {}
      for bound in declared do
        declaredSet := declaredSet.insert bound
      let mut merged := #[]
      for bound in declared do
        merged := merged.push bound
      for bound in stored do
        if !declaredSet.contains bound then
          merged := merged.push bound
      if merged.isEmpty then
        merged := merged.push input.defaultBound
      output := output.push merged.size.toUInt64
      for bound in merged do
        output := output.push bound
    cursor := rowEnd
  if cursor != words.size then return ⟨false, #[]⟩
  return ⟨true, output⟩

end ParserProofs.Runtime.MethodTypeParameterBounds

/- Original module: ProjectionComposition. -/

/-
Record-shaped projection composition table for the generated scalar binding.
-/

namespace ParserProofs.Runtime.ProjectionComposition

open ParserProofs.ProjectionComposition

structure Input where
  unused : UInt8

structure Result where
  table : UInt64

def encode (projection : Projection) : UInt64 :=
  match projection with
  | .invariant => 0
  | .out => 1
  | .«in» => 2
  | .star => 3
  | .invalid => 4

def row (declaration : Variance) : UInt64 :=
  encode (compose declaration .invariant) |||
    (encode (compose declaration .out) <<< 4) |||
    (encode (compose declaration .«in») <<< 8) |||
    (encode (compose declaration .star) <<< 12)

-- @describe word ParserProofs.Runtime.ProjectionComposition.run
def run (_ : Input) : Result :=
  ⟨row .invariant ||| (row .out <<< 16) ||| (row .«in» <<< 32)⟩

end ParserProofs.Runtime.ProjectionComposition

/- Original module: TypeArgumentSubstitution. -/

namespace ParserProofs.Runtime.TypeArgumentSubstitution

open ParserProofs.TypeArgumentSubstitution

private def decode (tag : UInt8) : Option Projection :=
  match tag with
  | 0 => some .invariant
  | 1 => some .contravariant
  | 2 => some .covariant
  | 3 => some .star
  | _ => none

private def encode : Projection → UInt8
  | .invariant => 0
  | .contravariant => 1
  | .covariant => 2
  | .star => 3

private def select (chain : ByteArray) : UInt8 :=
  let result := chain.foldlM (m := Option) (fun outer tag => (decode tag).map (compose outer)) .invariant
  (result.map encode).getD 255

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  projection : UInt8

-- @describe word ParserProofs.Runtime.TypeArgumentSubstitution.run
def run (input : ScanInput) : ScanResult :=
  ⟨select input.bytes⟩

end ParserProofs.Runtime.TypeArgumentSubstitution

/- Original module: UnsafeVarianceSymbols. -/

namespace ParserProofs.Runtime.UnsafeVarianceSymbols

open ParserProofs.UnsafeVarianceSymbols

@[extern "kswiftk_lean_unsafe_variance_exchange"]
opaque exchange (context : USize) (request : UInt8) (word : UInt64) : IO UInt64

private def absent : UInt64 := 0xffffffffffffffff

private def readChildren (context : USize) (count : UInt64) : IO (List UInt32) := do
  let mut children := []
  for index in [0:count.toNat] do
    let word ← exchange context 2 index.toUInt64
    if word != absent then
      children := word.toNat.toUInt32 :: children
  return children.reverse

private def loadReference (context : USize) (ref : UInt32) : IO Reference := do
  let word ← exchange context 0 ref.toNat.toUInt64
  if word >>> 63 != 0 then
    return .annotation word.toNat.toUInt32 ((word >>> 62) &&& 1 != 0)
  return .branches (← readChildren context word)

private def loadResolvedType (context : USize) (type : UInt32) : IO ResolvedType := do
  let word ← exchange context 1 type.toNat.toUInt64
  if word >>> 63 != 0 then
    return .parameter word.toNat.toUInt32 ((word >>> 62) &&& 1 != 0)
  return .branches (← readChildren context word)

private def inspect (context : USize) (base : UInt32) (symbols : Std.HashSet UInt32) :
    IO (Std.HashSet UInt32) := do
  let type ← exchange context 3 base.toNat.toUInt64
  if type == absent then
    return symbols
  collectResolved (loadResolvedType context) (fun symbol => do
    return (← exchange context 4 symbol.toNat.toUInt64) != 0) [type.toNat.toUInt32] symbols

@[export kswiftk_lean_unsafe_variance_collect]
def collect (context : USize) (root : UInt32) : IO UInt64 := do
  let symbols ← collectReferences (loadReference context) (inspect context) [root] ∅
  for symbol in symbols do
    let _ ← exchange context 5 symbol.toNat.toUInt64
  return 0

end ParserProofs.Runtime.UnsafeVarianceSymbols

/- Original module: DestinationHOFBound. -/

namespace ParserProofs.Runtime.DestinationHOFBound

open ParserProofs.DestinationHOFBound

structure Input where
  callee : UInt8
  isMapReceiver : Bool
  argumentCount : UInt64
  projection0 : UInt8
  projection1 : UInt8

structure Result where
  bound : UInt8
  arity : UInt64
  argument0 : UInt8
  argument1 : UInt8
  valid : Bool

def calleeFromCode : Nat → Option Callee
  | 0 => some .filterTo
  | 1 => some .filterNotTo
  | 2 => some .mapTo
  | 3 => some .flatMapTo
  | 4 => some .mapNotNullTo
  | 5 => some .mapIndexedTo
  | 6 => some .mapIndexedNotNullTo
  | 7 => some .flatMapIndexedTo
  -- Opcode 8 belonged to the retired associateTo fallback.
  | 9 => some .filterIndexedTo
  | 10 => some .mapKeysTo
  | 11 => some .mapValuesTo
  | _ => none

def projectionFromCode : Nat → Option Projection
  | 0 => some .invariant
  | 1 => some .out
  | 2 => some .«in»
  | 3 => some .star
  | 4 => some .missing
  | _ => none

def boundCode : Bound → UInt8
  | .mutableCollection => 0
  | .mutableMap => 1

def argumentCode : ArgumentPlan → UInt8
  | .useProjection => 0
  | .nothing => 1
  | .unused => 2

-- @describe word ParserProofs.Runtime.DestinationHOFBound.run
def run (input : Input) : Result :=
  match calleeFromCode input.callee.toNat,
        projectionFromCode input.projection0.toNat,
        projectionFromCode input.projection1.toNat with
  | some callee, some first, some second =>
    let planned := ParserProofs.DestinationHOFBound.plan
      callee input.isMapReceiver input.argumentCount.toNat first second
    ⟨boundCode planned.bound, UInt64.ofNat planned.arity,
      argumentCode planned.argument0, argumentCode planned.argument1, true⟩
  | _, _, _ => ⟨0, 0, 0, 0, false⟩

end ParserProofs.Runtime.DestinationHOFBound
