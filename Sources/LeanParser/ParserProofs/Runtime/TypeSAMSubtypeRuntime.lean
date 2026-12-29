import Init.Data.SInt.Basic
import ParserProofs.Runtime.DescriptionTransport
import ParserProofs.Runtime.ParameterPrefixes
import ParserProofs.TypeSAMSubtype

namespace ParserProofs.Runtime.EffectiveSAMFFI

@[extern "kswiftk_lean_sam_read_concrete_key"]
opaque readConcreteKey (context index : USize) : UInt64

@[extern "kswiftk_lean_sam_query"]
opaque query (context : USize) (kind : UInt8) (first second : UInt64) : IO UInt64

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.EffectiveSAMFFI.compute ParserProofs.Runtime.EffectiveSAMFFI.readConcreteKey ParserProofs.Runtime.EffectiveSAMFFI.query
@[export kswiftk_lean_sam_compute]
def compute (context concreteCount candidateCount : USize) : IO UInt64 := do
  let mut covered : Std.HashSet Nat := {}
  for i in [:concreteCount.toNat] do
    covered := covered.insert (readConcreteKey context (USize.ofNat i)).toNat
  let selected ← EffectiveSAM.select covered candidateCount.toNat
    (fun i => do
      let row ← query context 0 i.toUInt64 0
      return ⟨(row >>> 1).toNat, (row &&& 1) != 0⟩)
    (fun i => do
      let value ← query context 1 i.toUInt64 0
      return if value == 0 then none else some (value.toNat - 1))
    (fun newOwner oldOwner => do
      return (← query context 2 newOwner.toUInt64 oldOwner.toUInt64) != 0)
  return (selected.map (· + 1)).getD 0 |>.toUInt64

end ParserProofs.Runtime.EffectiveSAMFFI

namespace ParserProofs.Runtime.FunctionValueSAMFFI

open ParserProofs.FunctionValueSAM

@[extern "kswiftk_lean_function_value_sam_query"]
opaque query (context : USize) (operation : UInt8) (first second : UInt64) : IO UInt64

@[extern "kswiftk_lean_function_value_sam_write_binding"]
opaque writeBinding (context : USize) (function interface : UInt64) : IO Unit

private def ask (context : USize) : Ask UInt64 IO := fun request =>
  let read := query context
  let flag := fun operation first second => (· != 0) <$> read operation first second
  let type := fun operation first => (fun word => if word == 0 then none else some word) <$>
    read operation first 0
  match request with
  | .samFunction interface => type 0 interface
  | .withParameterNullability function parameter => read 1 function parameter
  | .expressionType => type 2 0
  | .isFunction source => flag 3 source 0
  | .hasWitness source target => flag 4 source target
  | .namedCallCandidateCount => UInt64.toNat <$> read 5 0 0
  | .candidateReturnsFunction index => flag 6 (UInt64.ofNat index) 0
  | .wasSamConverted => flag 7 0 0
  | .isClass source => flag 8 source 0
  | .isLambda => flag 9 0 0
  | .underlyingFunction => type 10 0
  | .mappedParameter => type 11 0
  | .isClassWhenNonNullable source => flag 12 source 0
  | .isSubtype source target => flag 13 source target

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionValueSAMFFI.plan ParserProofs.Runtime.FunctionValueSAMFFI.query ParserProofs.Runtime.FunctionValueSAMFFI.writeBinding
@[export kswiftk_lean_function_value_sam_plan]
def plan (context : USize) (operation : UInt8) (input : UInt64) : IO UInt64 := do
  match operation with
  | 0 => expectedType (ask context) input
  | 1 =>
    let some binding ← resolvedBinding (ask context) (input != 0) | return 0
    writeBinding context binding.function binding.interface
    return if binding.rebindExpression then 2 else 1
  | _ => throw (IO.userError "Invalid function-value SAM operation")

end ParserProofs.Runtime.FunctionValueSAMFFI

/-
Record-shaped function subtype acceptance for the generated word binding.
Input: structural flags (bit0 callableReferenceMismatch, bit1 countsEqual, bit2 suspendEqual,
bit3 nullabilityOk), returnCovariant, paramCount, then per-parameter contravariant bit.
-/

namespace ParserProofs.Runtime.FunctionSubtype

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  accepted : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word ParserProofs.Runtime.FunctionSubtype.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let flags := wordAt words 0
  let bit (n : UInt64) := (flags / n) % 2 == 1
  let returnCovariant := wordAt words 1 != 0
  let paramCount := (wordAt words 2).toNat
  let valid := words.size == 3 + paramCount
  let params := (List.range paramCount).map fun index => wordAt words (3 + index) != 0
  let accepted := functionSubtypeAccepted
    (bit 1) (bit 2) (bit 4) (bit 8) params returnCovariant
  ⟨if accepted then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.FunctionSubtype

/-
Record-shaped function type callable receiver scan for the generated scan binding.
-/

namespace ParserProofs.Runtime.FunctionTypeCallableReceiver

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  matched : Bool
  closeIndex : UInt64

-- @describe word ParserProofs.Runtime.FunctionTypeCallableReceiver.run
def run (input : Input) : Result :=
  let (matched, closeIndex) := ftcrScanWords (input.tokens.toList.map UInt64.toNat)
  ⟨matched, UInt64.ofNat closeIndex⟩

end ParserProofs.Runtime.FunctionTypeCallableReceiver

set_option warningAsError true

namespace TypeArguments.FFI

def emptyLambdaParamTypeArrowAt (depth : WhenSubjectTypeDepth) (previousWasColon : Bool)
    (kind : Kind) : Bool :=
  depth.isTopLevel && previousWasColon && kind == .arrow

theorem emptyLambdaParamTypeArrowRequiresTopLevelColon
    (candidate : emptyLambdaParamTypeArrowAt depth previousWasColon kind = true) :
    depth.isTopLevel = true ∧ previousWasColon = true ∧ kind = .arrow := by
  simp [emptyLambdaParamTypeArrowAt] at candidate
  rcases candidate with ⟨⟨topLevel, previousIsColon⟩, arrow⟩
  exact ⟨topLevel, previousIsColon, arrow⟩

theorem nestedArrowIsNotEmptyLambdaParamTypeArrow
    (nested : depth.isTopLevel = false) :
    emptyLambdaParamTypeArrowAt depth true .arrow = false := by
  simp [emptyLambdaParamTypeArrowAt, nested]

def findEmptyLambdaParamTypeArrow (input : Input) (index : Nat)
    (depth : WhenSubjectTypeDepth) (previousWasColon : Bool) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    let kind := (input.get index).kind
    if kind == .eof then none
    else if emptyLambdaParamTypeArrowAt depth previousWasColon kind then some index
    else findEmptyLambdaParamTypeArrow input (index + 1) (depth.step kind) (kind == .colon) fuel
termination_by structural fuel => fuel

theorem findEmptyLambdaParamTypeArrowStopsAtCurrentCandidate
    (topLevel : depth.isTopLevel = true)
    (previousIsColon : previousWasColon = true)
    (arrow : (input.get index).kind = .arrow) :
    findEmptyLambdaParamTypeArrow input index depth previousWasColon (fuel + 1) = some index := by
  simp [findEmptyLambdaParamTypeArrow, emptyLambdaParamTypeArrowAt, topLevel, previousIsColon, arrow]

theorem findEmptyLambdaParamTypeArrowSkipsNestedArrow
    (nested : depth.isTopLevel = false)
    (previousIsColon : previousWasColon = true)
    (arrow : (input.get index).kind = .arrow) :
    findEmptyLambdaParamTypeArrow input index depth previousWasColon (fuel + 1) =
      findEmptyLambdaParamTypeArrow input (index + 1) (depth.step .arrow) false fuel := by
  have arrowIsNotColon : (Kind.arrow == Kind.colon) = false := by decide
  simp [findEmptyLambdaParamTypeArrow, emptyLambdaParamTypeArrowAt, nested, previousIsColon, arrow,
    arrowIsNotColon]

end TypeArguments.FFI

namespace ParserProofs.Runtime.ErasedBridgeChecks

open ParserProofs.ErasedBridgeChecks

structure ScanInput where
  bytes : ByteArray
  nodeCount : UInt64
  startRaw : UInt64
  mode : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.ErasedBridgeChecks.run
def run (input : ScanInput) : ScanResult :=
  let nodes := parseNodes input.bytes.toList input.nodeCount.toNat
  match checkBound nodes input.startRaw.toNat (input.mode == 0) with
  | none => ⟨#[1, 0, 0]⟩
  | some raw => ⟨#[0, 1, UInt64.ofNat raw]⟩

end ParserProofs.Runtime.ErasedBridgeChecks

namespace ParserProofs.Runtime.ErasedBridgeCastDecision

structure DecisionInput where
  dispatchIsSubtype : Bool

structure DecisionResult where
  needsCast : Bool

-- @describe scalar ParserProofs.Runtime.ErasedBridgeCastDecision.run
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.ErasedBridgeChecks.needsArgumentCast input.dispatchIsSubtype⟩

end ParserProofs.Runtime.ErasedBridgeCastDecision

namespace ParserProofs.Runtime.ErasedBridgeCastPlan

open ParserProofs.ErasedBridgeChecks

structure ScanInput where
  bytes : ByteArray
  nodeCount : UInt64
  implementationRaw : UInt64
  dispatchRaw : UInt64
  implementationStartRaw : UInt64
  dispatchStartRaw : UInt64
  nullableAnyRaw : UInt64
  allowNonTypeParameterDispatch : Bool

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.ErasedBridgeCastPlan.run
def run (input : ScanInput) : ScanResult :=
  let nodes := parseNodes input.bytes.toList input.nodeCount.toNat
  match argumentCastPlan nodes input.implementationRaw.toNat input.dispatchRaw.toNat
      input.implementationStartRaw.toNat input.dispatchStartRaw.toNat input.nullableAnyRaw.toNat
      input.allowNonTypeParameterDispatch with
  | none => ⟨#[]⟩
  | some plan =>
    ⟨#[UInt64.ofNat plan.targetRaw, UInt64.ofNat plan.dispatchBoundRaw,
      if plan.targetNullable then 1 else 0]⟩

end ParserProofs.Runtime.ErasedBridgeCastPlan

namespace ParserProofs.Runtime.NestedCallTypeContainmentFFI

open ParserProofs.NestedCallTypeContainment

@[extern "kswiftk_lean_nested_call_type_read_node"]
opaque readNodeWord (context : USize) (type : UInt32) : UInt64

@[extern "kswiftk_lean_nested_call_type_read_child"]
opaque readChildWord (context : USize) (type : UInt32) (index : USize) : UInt64

private def decodeTag : UInt8 → TypeTag
  | 1 => .nothing
  | 2 => .error
  | _ => .other

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.NestedCallTypeContainmentFFI.compute ParserProofs.Runtime.NestedCallTypeContainmentFFI.readNodeWord ParserProofs.Runtime.NestedCallTypeContainmentFFI.readChildWord
@[export kswiftk_lean_nested_call_type_contains_compute]
def compute (context : USize) (root : UInt32) (target : UInt8) (depth : UInt64) : UInt8 :=
  let found := Id.run <| contains
    (fun type => do
      let word := readNodeWord context type
      pure { tag := decodeTag (word.toUInt8 &&& 3), childCount := (word >>> 2).toNat })
    (fun type index => do
      let word := readChildWord context type (USize.ofNat index)
      pure (if word == 0xffffffffffffffff then none else some word.toUInt32))
    (decodeTag target) (budget depth.toInt64.toInt) root
  if found then 1 else 0

end ParserProofs.Runtime.NestedCallTypeContainmentFFI

/-
Record-shaped mangled type-parameter canonicalization for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes.
-/

set_option warningAsError true

namespace ParserProofs.Runtime.MangledTypeParameterIDs

open ParserProofs.MangledTypeParameterIDs

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def packOutput (bytes : ByteArray) : Array UInt64 :=
  DescriptionTransport.packByteArray bytes

-- @describe word ParserProofs.Runtime.MangledTypeParameterIDs.run
def run (input : ScanInput) : ScanResult :=
  ⟨packOutput (canonicalizeBytes input.bytes.toList).toByteArray⟩

end ParserProofs.Runtime.MangledTypeParameterIDs
