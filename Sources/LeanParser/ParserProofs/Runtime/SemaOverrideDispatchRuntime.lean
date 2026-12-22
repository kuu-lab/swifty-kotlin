import ParserProofs.GeneratedEnumCodes
import ParserProofs.Runtime.LeanBatch
import ParserProofs.SemaOverrideDispatch
import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

/- Consolidated OverrideDispatch modules. Declarations remain in their original namespaces. -/

/-!
FFI wrapper for the argument mapping scan.

Input words:
  [paramCount, argCount, contextCount, contextOnly, context names (C),
   vararg flags (P), hasDefault flags (P), callableType flags (P),
   per argument 3 words: flags, valueParamRes, label]
  Context names and labels use 0 for absent or invalid names.
  flags bit0 labelPresent, bit1 spread, bit2 trailingExplicit, bit3 trailingMarker,
        bit4 bindsToLast, bit5 callable

Output words:
  [status, missingPlusOne, ctxCount, per ctx (argIdx, paramIdx)..., valueCount, per value (argIdx, paramIdx)...]
  status 0 = failure, 1 = missingParameterValue, 2 = success
-/
namespace ParserProofs.Runtime.ArgumentMappingFFI

open ParserProofs

@[extern "kswiftk_lean_argument_mapping_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_argument_mapping_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def bools (context : USize) (base count : Nat) : IO (Array Bool) := do
  let mut acc : Array Bool := #[]
  for i in [0:count] do
    acc := acc.push ((readWord context (UInt64.ofNat (base + i))).toNat != 0)
  return acc

private def writeContextMapping (context : USize) (mapping : List (Nat × Nat)) : IO Unit := do
  writeWord context (UInt64.ofNat mapping.length)
  for (ai, pi) in mapping do
    writeWord context (UInt64.ofNat ai)
    writeWord context (UInt64.ofNat pi)

@[export kswiftk_lean_argument_mapping_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 4 then
    return failure
  let p := (readWord context 0).toNat
  let a := (readWord context 1).toNat
  let c := (readWord context 2).toNat
  let contextOnly := readWord context 3 != 0
  let parameterBase := 4 + c
  if inputCount.toNat != parameterBase + 3 * p + 3 * a then
    return failure

  let mut contextFirst : Std.HashMap Nat Nat := {}
  for i in [0:c] do
    let name := (readWord context (UInt64.ofNat (4 + i))).toNat
    if name != 0 && contextFirst.getD name 0 == 0 then
      contextFirst := contextFirst.insert name (i + 1)

  let mut args : List AMArg := []
  for i in [0:a] do
    let base := parameterBase + 3 * p + 3 * i
    let flags := (readWord context (UInt64.ofNat base)).toNat
    let vres := (readWord context (UInt64.ofNat (base + 1))).toNat
    let label := (readWord context (UInt64.ofNat (base + 2))).toNat
    args := {
      labelPresent := flags % 2 == 1
      valueParamRes := vres
      ctxParamRes := contextFirst.getD label 0
      spread := (flags / 2) % 2 == 1
      trailingExplicit := (flags / 4) % 2 == 1
      trailingMarker := (flags / 8) % 2 == 1
      bindsToLast := (flags / 16) % 2 == 1
      callable := (flags / 32) % 2 == 1
    } :: args
  let argList := args.reverse

  if contextOnly then
    let mapping := amExplicitContextMapping argList
    let ctxMap := mapping.getD []
    writeWord context (if mapping.isSome then 2 else 0)
    writeWord context 0
    writeContextMapping context ctxMap
    writeWord context 0
    return UInt64.ofNat (4 + 2 * ctxMap.length)

  let vararg ← bools context parameterBase p
  let hasDefault ← bools context (parameterBase + p) p
  let callableType ← bools context (parameterBase + 2 * p) p
  let params : AMParams := { vararg, hasDefault, callableType }
  -- context pre-pass
  match amContextPass argList with
  | none =>
      writeWord context 0
      writeWord context 0
      writeWord context 0
      writeWord context 0
      return 4
  | some (ctxMap, valueIndices) =>
    -- compact value arguments and scan
    let argArray := argList.toArray
    let valueArgs := valueIndices.filterMap (fun i => argArray[i]?)
    match amScan params p valueArgs.length valueArgs with
    | .failure =>
        writeWord context 0
        writeWord context 0
        writeWord context 0
        writeWord context 0
        return 4
    | .missingParameterValue mp1 =>
        writeWord context 1
        writeWord context (UInt64.ofNat mp1)
        writeWord context 0
        writeWord context 0
        return 4
    | .success compactMapping =>
        -- remap compact value indices back to original argument indices
        writeWord context 2
        writeWord context 0
        writeContextMapping context ctxMap
        writeWord context (UInt64.ofNat compactMapping.length)
        let valueIndexArray := valueIndices.toArray
        for (ci, pi) in compactMapping do
          match valueIndexArray[ci]? with
          | some orig =>
            writeWord context (UInt64.ofNat orig)
            writeWord context (UInt64.ofNat pi)
          | none =>
            writeWord context 0
            writeWord context 0
        return UInt64.ofNat (3 + 2 * ctxMap.length + 1 + 2 * compactMapping.length)

-- Input: parameter count, mapping size, and one parameter index per source argument.
-- An out-of-range index encodes an absent binding or invalid argument. No output means rejection.
@[export kswiftk_lean_callable_value_order_compute]
def callableValueOrder (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount < 2 then
    return UInt64.ofNat (UInt64.size - 1)
  let parameterCount := (readWord context 0).toNat
  let mappingCount := (readWord context 1).toNat
  let mut targets := #[]
  for index in [2:inputCount.toNat] do
    targets := targets.push (readWord context (UInt64.ofNat index)).toNat
  let some order := amCallableValueOrder parameterCount mappingCount targets | return 0
  for index in order do
    writeWord context (UInt64.ofNat index)
  return UInt64.ofNat order.size

end ParserProofs.Runtime.ArgumentMappingFFI

set_option warningAsError true

namespace ParserProofs.Runtime.DiamondOverrideFFI

open ParserProofs.DiamondOverride

private def readIDs (context : USize) (limit offset : Nat) : IO (List Nat × Nat) := do
  let count := (← LeanBatch.read context offset.toUSize).toNat
  let endIndex := offset + 1 + count
  if endIndex > limit then
    throw (IO.userError "Truncated diamond override symbol list")
  let mut ids := []
  for index in [offset + 1:endIndex] do
    ids := (← LeanBatch.read context index.toUSize).toNat :: ids
  return (ids.reverse, endIndex)

private def readProviders (context : USize) (limit offset : Nat) :
    IO (List InterfaceProvider × Nat) := do
  let count := (← LeanBatch.read context offset.toUSize).toNat
  let endIndex := offset + 1 + 5 * count
  if endIndex > limit then
    throw (IO.userError "Truncated diamond override providers")
  let mut providers := []
  for index in [0:count] do
    let base := offset + 1 + 5 * index
    let implementation := (← LeanBatch.read context base.toUSize).toNat
    let directInterface := (← LeanBatch.read context (base + 1).toUSize).toNat
    let ownerInterface := (← LeanBatch.read context (base + 2).toUSize).toNat
    let depth := (← LeanBatch.read context (base + 3).toUSize).toNat
    let flags ← LeanBatch.read context (base + 4).toUSize
    if flags >= 4 then
      throw (IO.userError "Invalid diamond override provider flags")
    providers := {
      implementation, directInterface, ownerInterface, depth
      isConcrete := flags &&& 1 != 0
      isOverride := flags &&& 2 != 0
    } :: providers
  return (providers.reverse, endIndex)

private def writeConflict (context : USize) (conflict : Option Conflict) : IO Unit := do
  let (kind, ids) : UInt64 × List Nat := match conflict with
    | none => (0, [])
    | some (.superclass providers) => (1, providers)
    | some (.interfaces providers) => (2, providers)
  LeanBatch.append context kind
  LeanBatch.append context (UInt64.ofNat ids.length)
  for id in ids do
    LeanBatch.append context (UInt64.ofNat id)

private structure ImplementationSummary where
  first : Option Nat := none
  second : Option Nat := none

private def ImplementationSummary.add (summary : ImplementationSummary) (implementation : Nat) :
    ImplementationSummary :=
  match summary.first with
  | none => ⟨some implementation, none⟩
  | some first =>
    if first == implementation || summary.second == some implementation then
      summary
    else if summary.second.isNone then
      ⟨some first, some implementation⟩
    else
      summary

private def ImplementationSummary.merge (left right : ImplementationSummary) : ImplementationSummary :=
  let withFirst := match right.first with
    | some implementation => left.add implementation
    | none => left
  match right.second with
  | some implementation => withFirst.add implementation
  | none => withFirst

private def ImplementationSummary.conflictsWith (summary : ImplementationSummary) (implementation : Nat) : Bool :=
  match summary.first with
  | none => false
  | some first =>
    first != implementation ||
      (match summary.second with
      | some second => second != implementation
      | none => false)

private def overrideImplementationMap (providers : List InterfaceProvider) :
    Std.HashMap Nat ImplementationSummary := Id.run do
  let mut result : Std.HashMap Nat ImplementationSummary := {}
  for provider in providers do
    if provider.isOverride then
      result := result.insert provider.ownerInterface
        ((result.getD provider.ownerInterface {}).add provider.implementation)
  return result

private def inheritedImplementations (ancestors : Std.HashMap Nat (Std.HashSet Nat))
    (overrideByOwner : Std.HashMap Nat ImplementationSummary) (owner : Nat) : ImplementationSummary := Id.run do
  let mut result : ImplementationSummary := {}
  for ancestor in ancestors.getD owner {} do
    result := result.merge (overrideByOwner.getD ancestor {})
  return result

private def fastUncoveredProviders (ancestors : Std.HashMap Nat (Std.HashSet Nat)) (covered : Nat → Bool)
    (providers : List InterfaceProvider) : List InterfaceProvider := Id.run do
  let overrideByOwner := overrideImplementationMap providers
  let mut cache : Std.HashMap Nat ImplementationSummary := {}
  let mut reversed : List InterfaceProvider := []
  for candidate in providers do
    if !covered candidate.ownerInterface then
      let inherited ← match cache[candidate.ownerInterface]? with
        | some summary => pure summary
        | none => do
          let summary := inheritedImplementations ancestors overrideByOwner candidate.ownerInterface
          cache := cache.insert candidate.ownerInterface summary
          pure summary
      if !inherited.conflictsWith candidate.implementation then
        reversed := candidate :: reversed
  return reversed.reverse

private def uniqueNatsInOrder (values : List Nat) : List Nat := Id.run do
  let mut seen : Std.HashSet Nat := {}
  let mut reversed := []
  for value in values do
    if !seen.contains value then
      seen := seen.insert value
      reversed := value :: reversed
  return reversed.reverse

private def fastClassify (superclassMembers : List Nat) (uncovered : List InterfaceProvider) :
    Option Conflict :=
  if !superclassMembers.isEmpty && uncovered.any (·.isConcrete) then
    some (.superclass (superclassMembers ++ uncovered.map (·.implementation)))
  else do
    let depth ← (uncovered.map (·.depth)).min?
    let nearest := uncovered.filter (·.depth == depth)
    let branches := uniqueNatsInOrder (nearest.map (·.directInterface))
    let implementations := uniqueNatsInOrder (nearest.map (·.implementation))
    if nearest.any (·.isConcrete) && 1 < implementations.length && 1 < branches.length then
      some (.interfaces (branches.mergeSort (· ≤ ·)))
    else none

private def fastDecide (ancestors : Std.HashMap Nat (Std.HashSet Nat)) (covered : Nat → Bool)
    (superclassMembers : List Nat) (providers : List InterfaceProvider) : Option Conflict :=
  fastClassify superclassMembers (fastUncoveredProviders ancestors covered providers)

@[export kswiftk_lean_diamond_override_compute]
def compute (context inputCount : USize) : IO Unit := do
  let limit := inputCount.toNat
  let bucketCount := (← LeanBatch.read context 0).toNat
  let ownerCount := (← LeanBatch.read context 1).toNat
  if 2 + 2 * ownerCount + 3 * bucketCount > limit then
    throw (IO.userError "Truncated diamond override input")
  let mut next := 2
  let mut ancestors : Std.HashMap Nat (Std.HashSet Nat) := {}
  for _ in [0:ownerCount] do
    let owner := (← LeanBatch.read context next.toUSize).toNat
    let (inherited, endIndex) ← readIDs context limit (next + 1)
    ancestors := ancestors.insert owner (Std.HashSet.ofList inherited)
    next := endIndex
  for _ in [0:bucketCount] do
    let (superclassMembers, coveredOffset) ← readIDs context limit next
    let (covered, providersOffset) ← readIDs context limit coveredOffset
    let (providers, endIndex) ← readProviders context limit providersOffset
    let coveredOwners := Std.HashSet.ofList covered
    writeConflict context (fastDecide ancestors coveredOwners.contains superclassMembers providers)
    next := endIndex
  if next != limit then
    throw (IO.userError "Trailing diamond override input")

end ParserProofs.Runtime.DiamondOverrideFFI

namespace ParserProofs.Runtime.FunctionCallableArgumentShapeFFI

open ParserProofs.FunctionCallableArgumentShape
open ParserProofs.GeneratedEnumCodes

@[extern "kswiftk_lean_function_callable_shape_dispatch_matches"]
opaque dispatchMatches (context : USize) : IO Bool

@[extern "kswiftk_lean_function_callable_shape_probe_argument"]
opaque probeArgument (context : USize) (index : UInt64) (receiverIsExplicit : Bool) : IO Bool

private def integerParameter (tag : UInt64) : IntegerParameter :=
  if tag.toNat == primitiveTypeByte then .byte
  else if tag.toNat == primitiveTypeShort then .short
  else if tag.toNat == primitiveTypeLong then .long
  else if tag.toNat == primitiveTypeUbyte then .ubyte
  else if tag.toNat == primitiveTypeUshort then .ushort
  else if tag.toNat == primitiveTypeUlong then .ulong
  else .other

@[export kswiftk_lean_function_callable_shape_argument_accepts]
def acceptsProbedArgument (tag : UInt8) (first second : UInt64) : Bool :=
  argumentAccepts (match tag with
    | 1 => .typeParameter
    | 2 => .subtype
    | 3 => .signedIntegerLiteral first.toInt64.toInt (integerParameter second)
    | 4 => .compatibleCallableReference
    | 5 => .acceptsUnknownLambdaArity
    | 6 => .lambdaArity first.toNat second.toNat
    | 7 => .unsignedIntegerLiteral first.toNat (integerParameter second)
    | _ => .incompatible)

@[export kswiftk_lean_function_callable_shape_accepts]
def acceptsFromSwift (context : USize) (site : UInt8)
    (hasReceiver nonNull hasTypeArguments hasLabels hasSpread : Bool)
    (parameterCount inferredCount argumentCount : UInt64) : IO UInt64 := do
  let callSite := match site with
    | 0 => some CallSite.boundValue
    | 1 => some CallSite.memberProperty
    | 2 => some CallSite.extensionProperty
    | _ => none
  let some callSite := callSite | return 0
  let accepted ← accepts callSite hasReceiver nonNull hasTypeArguments hasLabels hasSpread
    parameterCount.toNat inferredCount.toNat argumentCount.toNat
    (fun _ => dispatchMatches context)
    (fun index => probeArgument context index.toUInt64)
  return if accepted then 1 else 0

end ParserProofs.Runtime.FunctionCallableArgumentShapeFFI

namespace ParserProofs.Runtime.MethodIdentity
open ParserProofs.MethodIdentity

@[extern "kswiftk_lean_method_identity_read"]
opaque readField (context : USize) (field : UInt8) (id peer : UInt32) (index : USize) : UInt64

def shape (ctx : USize) (id : UInt32) : Shape := readField ctx 0 id 0 0
def sameIdentity (ctx : USize) (lhs rhs : UInt32) : Bool := readField ctx 1 lhs rhs 0 == 1
def functionCount (ctx : USize) (id group : UInt32) : USize := (readField ctx 2 id group 0).toUSize
def functionChild (ctx : USize) (id group : UInt32) (index : USize := 0) : UInt32 :=
  (readField ctx 3 id group index).toUInt32
def nominalCount (ctx : USize) (id : UInt32) : USize := (readField ctx 4 id 0 0).toUSize
def projection (ctx : USize) (id candidate : UInt32) (index : USize) : UInt64 :=
  readField ctx 5 id candidate index
def kClassChild (ctx : USize) (id : UInt32) : UInt32 := (readField ctx 6 id 0 0).toUInt32

private theorem nextIndexDecreases (index count : USize) (inRange : index < count) :
    count.toNat - (index + 1).toNat < count.toNat - index.toNat := by
  have hi := USize.lt_iff_toNat_lt.mp inRange
  have hc := USize.toNat_lt_size count
  have nextWithin : index.toNat + 1 < USize.size := by omega
  simp only [USize.toNat_add, USize.toNat_one]
  change count.toNat - ((index.toNat + 1) % USize.size) < count.toNat - index.toNat
  rw [Nat.mod_eq_of_lt nextWithin]
  omega

-- Argument rows have a finite count; only descent into child types is partial.
@[specialize childMatches] private def functionListMatch
    (childMatches : USize → Bool → UInt32 → UInt32 → Bool)
    (ctx : USize) (wildcards : Bool) (lhs rhs group : UInt32)
    (index count : USize) : Bool :=
  if inRange : index < count then
    childMatches ctx wildcards (functionChild ctx lhs group index)
      (functionChild ctx rhs group index) &&
      functionListMatch childMatches ctx wildcards lhs rhs group (index + 1) count
  else true
termination_by count.toNat - index.toNat
decreasing_by exact nextIndexDecreases index count inRange

@[inline] private def functionGroupMatch
    (childMatches : USize → Bool → UInt32 → UInt32 → Bool)
    (ctx : USize) (wildcards : Bool) (lhs rhs group : UInt32) : Bool :=
  let count := functionCount ctx lhs group
  count == functionCount ctx rhs group &&
    functionListMatch childMatches ctx wildcards lhs rhs group 0 count

@[specialize childMatches] private def nominalArgsMatch
    (childMatches : USize → Bool → UInt32 → UInt32 → Bool)
    (ctx : USize) (wildcards : Bool) (lhs rhs : UInt32)
    (index count : USize) : Bool :=
  if inRange : index < count then
    let lhsArg := projection ctx lhs lhs index
    let rhsArg := projection ctx rhs lhs index
    projectionsMatch lhsArg rhsArg &&
      (projectionTag lhsArg == 3 || childMatches ctx wildcards lhsArg.toUInt32 rhsArg.toUInt32) &&
      nominalArgsMatch childMatches ctx wildcards lhs rhs (index + 1) count
  else true
termination_by count.toNat - index.toNat
decreasing_by exact nextIndexDecreases index count inRange

partial def typesMatch (ctx : USize) (wildcards : Bool) (lhs rhs : UInt32) : Bool :=
  if lhs == rhs then true
  else
    let right := shape ctx rhs
    if interfaceWildcard wildcards right then true
    else
      let left := shape ctx lhs
      if tag left != tag right then false
      else
        match tag left with
        | 1 => unitMatch left right
        | 2 | 6 => sameIdentity ctx lhs rhs && nullableMatch left right
        | 3 | 4 | 5 => nullableMatch left right
        | 7 =>
          -- The upper shape bits encode suspend and receiver presence.
          (left >>> 10) == (right >>> 10) && nullableMatch left right &&
            functionGroupMatch typesMatch ctx wildcards lhs rhs 0 &&
            ((left &&& 2048) == 0 || typesMatch ctx wildcards (functionChild ctx lhs 1) (functionChild ctx rhs 1)) &&
            functionGroupMatch typesMatch ctx wildcards lhs rhs 2 &&
            typesMatch ctx wildcards (functionChild ctx lhs 3) (functionChild ctx rhs 3) &&
            functionGroupMatch typesMatch ctx wildcards lhs rhs 4
        | 8 =>
          sameIdentity ctx lhs rhs && nullableMatch left right &&
            (let count := nominalCount ctx lhs
             count == nominalCount ctx rhs && nominalArgsMatch typesMatch ctx wildcards lhs rhs 0 count)
        | 9 => nullableMatch left right &&
            typesMatch ctx wildcards (kClassChild ctx lhs) (kClassChild ctx rhs)
        | _ => false

@[export kswiftk_lean_method_identity_compute]
def compute (context : USize) (wildcards : Bool) (lhs rhs : UInt32) : Bool :=
  typesMatch context wildcards lhs rhs

end ParserProofs.Runtime.MethodIdentity

namespace ParserProofs.Runtime.NominalInvokeApplicabilityFFI

open ParserProofs.NominalInvokeApplicability

def tierCode : Tier → UInt8
  | .member => 0
  | .dispatchExtension => 1
  | .scopedExtension => 2

@[extern "kswiftk_lean_nominal_invoke_read_tier"]
opaque readTier (context : USize) (tier : UInt8) : IO UInt8

@[export kswiftk_lean_nominal_invoke_select_tier]
def selectTier (context : USize) : IO UInt64 := do
  let selected ← select fun tier => do
    match (← readTier context (tierCode tier)).toNat with
    | 0 => pure .empty
    | 1 => pure .inapplicable
    | 2 => pure .applicable
    | _ => throw (IO.userError "Invalid nominal invoke tier status")
  return selected.map (fun tier => UInt64.ofNat (tierCode tier).toNat) |>.getD 3

@[export kswiftk_lean_nominal_invoke_lambda_matches_arity]
def matchLambda (arity expected : UInt64) (hasExpected acceptsUnknown : UInt8) : UInt8 :=
  let expectedArity := if hasExpected == 0 then none else some expected.toNat
  if lambdaMatchesArity arity.toNat expectedArity (acceptsUnknown != 0) then 1 else 0

end ParserProofs.Runtime.NominalInvokeApplicabilityFFI

/- Typed word-ABI bridge for primitive `floorDiv` user-extension override. -/

namespace ParserProofs.Runtime.PrimitiveFloorDivOverride

structure ScanInput where
  candidates : Array UInt64
  receiverIsPrimitive : Bool

structure ScanResult where
  hasUserExtension : Bool

-- @describe word ParserProofs.Runtime.PrimitiveFloorDivOverride.run
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.PrimitiveFloorDivOverride.hasUserExtension
    input.receiverIsPrimitive input.candidates⟩

end ParserProofs.Runtime.PrimitiveFloorDivOverride

/-
Record-shaped virtual-call dispatch planning for the generated scan binding.
Input is the five fixed words `[argumentCount, selectorKind, slot0, slot1,
appendThrown]`; the trailing array reproduces the original
`[count, kind, slot0, slot1, thrownChannel, positions...]` encoding.
Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.VirtualCallPlan

open ParserProofs.VirtualCallPlan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def selectorOf (kind slot0 slot1 : UInt64) : Option DispatchSelector :=
  if kind == 0 then
    some (.vtable slot0.toNat)
  else if kind == 1 then
    some (.itable slot0.toNat slot1.toNat)
  else if kind == 2 then
    some (.itableDynamic slot0.toNat slot1.toNat)
  else
    none

private def selectorKind : DispatchSelector → UInt64
  | .vtable _ => 0
  | .itable _ _ => 1
  | .itableDynamic _ _ => 2

private def selectorSlot0 : DispatchSelector → UInt64
  | .vtable slot => UInt64.ofNat slot
  | .itable interfaceSlot _ => UInt64.ofNat interfaceSlot
  | .itableDynamic interfaceType _ => UInt64.ofNat interfaceType

private def selectorSlot1 : DispatchSelector → UInt64
  | .vtable _ => 0
  | .itable _ methodSlot => UInt64.ofNat methodSlot
  | .itableDynamic _ methodSlot => UInt64.ofNat methodSlot

private def encodeThrownChannelPosition : Option Nat → UInt64
  | none => 0
  | some position => UInt64.ofNat (position + 1)

-- @describe word ParserProofs.Runtime.VirtualCallPlan.run
def run (input : Input) : Result :=
  if input.words.size != 5 then ⟨0, #[]⟩
  else
    let argumentCount := input.words.getD 0 0
    let kind := input.words.getD 1 0
    let slot0 := input.words.getD 2 0
    let slot1 := input.words.getD 3 0
    let appendThrown := input.words.getD 4 0 != 0
    match selectorOf kind slot0 slot1 with
    | none => ⟨0, #[]⟩
    | some selector =>
      let plan := ParserProofs.VirtualCallPlan.plan argumentCount.toNat selector appendThrown
      let positions := plan.argumentPositions.map UInt64.ofNat
      ⟨1, (([
        UInt64.ofNat plan.argumentPositions.length,
        selectorKind plan.selector,
        selectorSlot0 plan.selector,
        selectorSlot1 plan.selector,
        encodeThrownChannelPosition plan.thrownChannelPosition
      ] ++ positions) : List UInt64).toArray⟩

end ParserProofs.Runtime.VirtualCallPlan
