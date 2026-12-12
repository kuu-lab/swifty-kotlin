import Init.Data.SInt.Basic
import ParserProofs.Runtime.ParameterPrefixes
import ParserProofs.TypeSAMSubtype
import Std.Data.HashMap

namespace ParserProofs.Runtime.EffectiveSAMFFI

@[extern "kswiftk_lean_sam_read_concrete_key"]
opaque readConcreteKey (context index : USize) : UInt64

@[extern "kswiftk_lean_sam_query"]
opaque query (context : USize) (kind : UInt8) (first second : UInt64) : IO UInt64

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
private opaque query (context : USize) (operation : UInt8) (first second : UInt64) : IO UInt64

@[extern "kswiftk_lean_function_value_sam_write_binding"]
private opaque writeBinding (context : USize) (function interface : UInt64) : IO Unit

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
  dispatchIsSubtype : UInt8

structure DecisionResult where
  needsCast : UInt8

-- @describe scalar ParserProofs.Runtime.ErasedBridgeCastDecision.run
def run (input : DecisionInput) : DecisionResult :=
  if ParserProofs.ErasedBridgeChecks.needsArgumentCast (input.dispatchIsSubtype != 0) then ⟨1⟩ else ⟨0⟩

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

private structure ByteKey where
  bytes : ByteArray

private instance : BEq ByteKey where
  beq a b :=
    if a.bytes.size != b.bytes.size then
      false
    else
      Id.run do
        for i in [0:a.bytes.size] do
          if a.bytes.get! i != b.bytes.get! i then
            return false
        return true

private instance : Hashable ByteKey where
  hash key :=
    Id.run do
      let mut h : UInt64 := 14695981039346656037
      for i in [0:key.bytes.size] do
        h := (h ^^^ (key.bytes.get! i).toUInt64) * 1099511628211
      return h

private def pushDecimalDigits (out : ByteArray) (n : Nat) : ByteArray := Id.run do
  let digits := (Nat.repr n).toUTF8
  let mut acc := out
  for i in [0:digits.size] do
    acc := acc.push (digits.get! i)
  return acc

private def canonicalizeFast (bytes : ByteArray) : ByteArray := Id.run do
  let total := bytes.size
  let mut out := ByteArray.emptyWithCapacity total
  let mut mappings : Std.HashMap ByteKey Nat := {}
  let mut nextIndex : Nat := 0
  let mut pos : Nat := 0
  while pos < total do
    let byte := bytes.get! pos
    if byte != tByte || pos + 1 >= total then
      out := out.push byte
      pos := pos + 1
    else
      let digitStart := if bytes.get! (pos + 1) == minusByte then pos + 2 else pos + 1
      if digitStart >= total || !isDigit (bytes.get! digitStart) then
        out := out.push byte
        pos := pos + 1
      else
        let mut tokenEnd := digitStart + 1
        while tokenEnd < total && isDigit (bytes.get! tokenEnd) do
          tokenEnd := tokenEnd + 1
        let rawKey : ByteKey := ⟨bytes.extract (pos + 1) tokenEnd⟩
        let canonicalIndex ← match mappings[rawKey]? with
          | some existing => pure existing
          | none =>
            let idx := nextIndex
            mappings := mappings.insert rawKey idx
            nextIndex := nextIndex + 1
            pure idx
        out := out.push tByte
        out := pushDecimalDigits out canonicalIndex
        pos := tokenEnd
  return out

def packOutput (bytes : ByteArray) : Array UInt64 := Id.run do
  let total := bytes.size
  let wordCount := (total + 7) / 8
  let mut words : Array UInt64 := Array.mkEmpty (wordCount + 1)
  words := words.push (UInt64.ofNat total)
  for w in [0:wordCount] do
    let base := w * 8
    let mut word : UInt64 := 0
    for b in [0:8] do
      let idx := base + b
      if idx < total then
        word := word ||| ((bytes.get! idx).toUInt64 <<< (UInt64.ofNat (b * 8)))
    words := words.push word
  return words

-- @describe word ParserProofs.Runtime.MangledTypeParameterIDs.run
def run (input : ScanInput) : ScanResult :=
  ⟨packOutput (canonicalizeFast input.bytes)⟩

end ParserProofs.Runtime.MangledTypeParameterIDs
