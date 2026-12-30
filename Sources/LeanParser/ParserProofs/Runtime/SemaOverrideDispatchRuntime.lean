import ParserProofs.GeneratedEnumCodes
import ParserProofs.Runtime.LeanBatch
import ParserProofs.SemaOverrideDispatch
import Std.Data.HashMap
import Std.Data.HashSet.Lemmas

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

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  words : Array UInt64

private def bools (words : Array UInt64) (base count : Nat) : Array Bool :=
  (words.extract base (base + count)).map (· != 0)

private def encodeMapping (mapping : List (Nat × Nat)) : Array UInt64 := Id.run do
  let mut output := #[mapping.length.toUInt64]
  for (ai, pi) in mapping do
    output := output.push ai.toUInt64 |>.push pi.toUInt64
  return output

-- @describe word ParserProofs.Runtime.ArgumentMappingFFI.run
def run (input : Input) : Result := Id.run do
  let words := input.words
  if words.size < 4 then return ⟨false, #[]⟩
  let p := words[0]!.toNat
  let a := words[1]!.toNat
  let c := words[2]!.toNat
  let contextOnly := words[3]! != 0
  let parameterBase := 4 + c
  if words.size != parameterBase + 3 * p + 3 * a then return ⟨false, #[]⟩

  let mut contextFirst : Std.HashMap Nat Nat := {}
  for i in [0:c] do
    let name := words[4 + i]!.toNat
    if name != 0 && contextFirst.getD name 0 == 0 then
      contextFirst := contextFirst.insert name (i + 1)

  let mut args : List AMArg := []
  for i in [0:a] do
    let base := parameterBase + 3 * p + 3 * i
    let flags := words[base]!.toNat
    let vres := words[base + 1]!.toNat
    let label := words[base + 2]!.toNat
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
    return ⟨true, #[if mapping.isSome then 2 else 0, 0] ++ encodeMapping ctxMap ++ #[0]⟩

  let params : AMParams := {
    vararg := bools words parameterBase p
    hasDefault := bools words (parameterBase + p) p
    callableType := bools words (parameterBase + 2 * p) p
  }
  match amContextPass argList with
  | none => return ⟨true, #[0, 0, 0, 0]⟩
  | some (ctxMap, valueIndices) =>
    let argArray := argList.toArray
    let valueArgs := valueIndices.filterMap (fun i => argArray[i]?)
    match amScan params p valueArgs.length valueArgs with
    | .failure => return ⟨true, #[0, 0, 0, 0]⟩
    | .missingParameterValue mp1 => return ⟨true, #[1, mp1.toUInt64, 0, 0]⟩
    | .success compactMapping =>
      let valueIndexArray := valueIndices.toArray
      let actualMapping := compactMapping.map fun (ci, pi) =>
        match valueIndexArray[ci]? with
        | some orig => (orig, pi)
        | none => (0, 0)
      return ⟨true, #[2, 0] ++ encodeMapping ctxMap ++ encodeMapping actualMapping⟩

end ParserProofs.Runtime.ArgumentMappingFFI

namespace ParserProofs.Runtime.CallableValueOrderFFI

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  order : Array UInt64

-- @describe word ParserProofs.Runtime.CallableValueOrderFFI.run
def run (input : Input) : Result :=
  let words := input.words
  if words.size < 2 then ⟨false, #[]⟩
  else
    match amCallableValueOrder words[0]!.toNat words[1]!.toNat
        ((words.extract 2 words.size).map UInt64.toNat) with
    | none => ⟨true, #[]⟩
    | some order => ⟨true, order.map Nat.toUInt64⟩

end ParserProofs.Runtime.CallableValueOrderFFI

set_option warningAsError true

namespace ParserProofs.Runtime.DiamondOverrideFFI

open ParserProofs.DiamondOverride

private def readIDs (words : Array UInt64) (limit offset : Nat) : Option (List Nat × Nat) := do
  let count := (← words[offset]?).toNat
  let endIndex := offset + 1 + count
  if endIndex > limit then
    return ← none
  let mut ids := []
  for index in [offset + 1:endIndex] do
    ids := (← words[index]?).toNat :: ids
  return (ids.reverse, endIndex)

private def readProviders (words : Array UInt64) (limit offset : Nat) :
    Option (List InterfaceProvider × Nat) := do
  let count := (← words[offset]?).toNat
  let endIndex := offset + 1 + 5 * count
  if endIndex > limit then
    return ← none
  let mut providers := []
  for index in [0:count] do
    let base := offset + 1 + 5 * index
    let implementation := (← words[base]?).toNat
    let directInterface := (← words[base + 1]?).toNat
    let ownerInterface := (← words[base + 2]?).toNat
    let depth := (← words[base + 3]?).toNat
    let flags ← words[base + 4]?
    if flags >= 4 then
      return ← none
    providers := {
      implementation, directInterface, ownerInterface, depth
      isConcrete := flags &&& 1 != 0
      isOverride := flags &&& 2 != 0
    } :: providers
  return (providers.reverse, endIndex)

private def conflictWords (conflict : Option Conflict) : Array UInt64 :=
  let (kind, ids) : UInt64 × List Nat := match conflict with
    | none => (0, [])
    | some (.superclass providers) => (1, providers)
    | some (.interfaces providers) => (2, providers)
  #[kind, UInt64.ofNat ids.length] ++ (ids.map UInt64.ofNat).toArray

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

private def ImplementationSummary.conflictsWith (summary : ImplementationSummary) (implementation : Nat) : Bool :=
  match summary.first with
  | none => false
  | some first =>
    first != implementation ||
      (match summary.second with
      | some second => second != implementation
      | none => false)

-- The transport map is owner -> ancestors. Index an overriding
-- implementation under each owner it overrides, not under its own owner.
-- Keeping up to two distinct implementation IDs is enough to answer whether
-- an ancestor provider has a different overriding implementation.
private def overridingImplementationsByAncestor
    (ancestors : Std.HashMap Nat (Std.HashSet Nat))
    (providers : List InterfaceProvider) : Std.HashMap Nat ImplementationSummary := Id.run do
  let mut result : Std.HashMap Nat ImplementationSummary := {}
  for provider in providers do
    if provider.isOverride then
      for ancestor in ancestors.getD provider.ownerInterface {} do
        result := result.insert ancestor ((result.getD ancestor {}).add provider.implementation)
  return result

private def fastUncoveredProviders (ancestors : Std.HashMap Nat (Std.HashSet Nat)) (covered : Nat → Bool)
    (providers : List InterfaceProvider) : List InterfaceProvider :=
  let overriding := overridingImplementationsByAncestor ancestors providers
  providers.filter fun candidate =>
    !covered candidate.ownerInterface &&
      !(overriding.getD candidate.ownerInterface {}).conflictsWith candidate.implementation

-- Use the same classifier as the specification, whose @[csimp] theorem
-- already selects the linear-time deduplication implementation.
def fastDecide (ancestors : Std.HashMap Nat (Std.HashSet Nat)) (covered : Nat → Bool)
    (superclassMembers : List Nat) (providers : List InterfaceProvider) : Option Conflict :=
  classify superclassMembers (fastUncoveredProviders ancestors covered providers)

private def compute (words : Array UInt64) : Option (Array UInt64) := do
  let limit := words.size
  let bucketCount := (← words[0]?).toNat
  let ownerCount := (← words[1]?).toNat
  if 2 + 2 * ownerCount + 3 * bucketCount > limit then return ← none
  let mut next := 2
  let mut ancestors : Std.HashMap Nat (Std.HashSet Nat) := {}
  for _ in [0:ownerCount] do
    let owner := (← words[next]?).toNat
    let (inherited, endIndex) ← readIDs words limit (next + 1)
    ancestors := ancestors.insert owner (Std.HashSet.ofList inherited)
    next := endIndex
  let mut output := #[]
  for _ in [0:bucketCount] do
    let (superclassMembers, coveredOffset) ← readIDs words limit next
    let (covered, providersOffset) ← readIDs words limit coveredOffset
    let (providers, endIndex) ← readProviders words limit providersOffset
    let coveredOwners := Std.HashSet.ofList covered
    for word in conflictWords (fastDecide ancestors coveredOwners.contains superclassMembers providers) do
      output := output.push word
    next := endIndex
  if next != limit then return ← none
  return output

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  conflicts : Array UInt64

-- @describe word ParserProofs.Runtime.DiamondOverrideFFI.run
def run (input : Input) : Result :=
  match compute input.words with
  | some words => ⟨true, words⟩
  | none => ⟨false, #[]⟩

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

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsFromSwift ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.dispatchMatches ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.probeArgument ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsProbedArgument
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

-- Argument rows have a finite count; descent uses the checked pair path below.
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

-- Pair IDs, rather than either ID alone: a malformed cycle in one graph
-- must not reject a finite comparison with a different peer. Each sibling
-- starts with the same ancestor path so repeated DAG visits remain observable.
private def pairKey (lhs rhs : UInt32) : Nat :=
  lhs.toNat * UInt32.size + rhs.toNat

private theorem pairKeyBound (lhs rhs : UInt32) :
    pairKey lhs rhs < UInt32.size * UInt32.size := by
  have hl := UInt32.toNat_lt_size lhs
  have hr := UInt32.toNat_lt_size rhs
  unfold pairKey
  change lhs.toNat < 4294967296 at hl
  change rhs.toNat < 4294967296 at hr
  change lhs.toNat * 4294967296 + rhs.toNat < 4294967296 * 4294967296
  omega

private theorem pairKeyInjective (lhs rhs otherLhs otherRhs : UInt32)
    (equal : pairKey lhs rhs = pairKey otherLhs otherRhs) :
    lhs = otherLhs ∧ rhs = otherRhs := by
  have hr := UInt32.toNat_lt_size rhs
  have ho := UInt32.toNat_lt_size otherRhs
  unfold pairKey at equal
  change rhs.toNat < 4294967296 at hr
  change otherRhs.toNat < 4294967296 at ho
  change lhs.toNat * 4294967296 + rhs.toNat =
    otherLhs.toNat * 4294967296 + otherRhs.toNat at equal
  exact ⟨UInt32.toNat_inj.mp (by omega), UInt32.toNat_inj.mp (by omega)⟩

private abbrev PairPath := { ids : List Nat //
  ids.Nodup ∧ ∀ id ∈ ids, id < UInt32.size * UInt32.size }

private def emptyPairPath : PairPath := ⟨[], by simp⟩

private def extendPairPath (path : PairPath) (lhs rhs : UInt32)
    (fresh : pairKey lhs rhs ∉ path.val) : PairPath :=
  ⟨pairKey lhs rhs :: path.val, by
    refine ⟨List.nodup_cons.mpr ⟨fresh, path.property.1⟩, ?_⟩
    intro id member
    rcases List.mem_cons.mp member with same | existing
    · subst id; exact pairKeyBound lhs rhs
    · exact path.property.2 id existing⟩

private theorem pairPathBound (path : PairPath) :
    path.val.length ≤ UInt32.size * UInt32.size := by
  have subset : path.val ⊆ List.range (UInt32.size * UInt32.size) :=
    fun id present => List.mem_range.mpr (path.property.2 id present)
  simpa using path.property.1.length_le_of_subset subset

private theorem extendPairPathDecreases (path : PairPath) (lhs rhs : UInt32)
    (fresh : pairKey lhs rhs ∉ path.val) :
    UInt32.size * UInt32.size - (extendPairPath path lhs rhs fresh).val.length <
      UInt32.size * UInt32.size - path.val.length := by
  have bound := pairPathBound (extendPairPath path lhs rhs fresh)
  simp only [extendPairPath, List.length_cons] at bound ⊢
  omega

private def typesMatchOnPath (path : PairPath) (ctx : USize) (wildcards : Bool)
    (lhs rhs : UInt32) : Bool :=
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
        | 7 | 8 | 9 =>
          if cycle : pairKey lhs rhs ∈ path.val then false
          else
            let next := extendPairPath path lhs rhs cycle
            let childMatches := fun ctx wildcards childLhs childRhs =>
              typesMatchOnPath next ctx wildcards childLhs childRhs
            match tag left with
            | 7 =>
              -- The upper shape bits encode suspend and receiver presence.
              (left >>> 10) == (right >>> 10) && nullableMatch left right &&
                functionGroupMatch childMatches ctx wildcards lhs rhs 0 &&
                ((left &&& 2048) == 0 || childMatches ctx wildcards (functionChild ctx lhs 1) (functionChild ctx rhs 1)) &&
                functionGroupMatch childMatches ctx wildcards lhs rhs 2 &&
                childMatches ctx wildcards (functionChild ctx lhs 3) (functionChild ctx rhs 3) &&
                functionGroupMatch childMatches ctx wildcards lhs rhs 4
            | 8 =>
              sameIdentity ctx lhs rhs && nullableMatch left right &&
                (let count := nominalCount ctx lhs
                 count == nominalCount ctx rhs && nominalArgsMatch childMatches ctx wildcards lhs rhs 0 count)
            | 9 => nullableMatch left right &&
                childMatches ctx wildcards (kClassChild ctx lhs) (kClassChild ctx rhs)
            | _ => false
        | _ => false
termination_by UInt32.size * UInt32.size - path.val.length
decreasing_by exact extendPairPathDecreases path lhs rhs cycle

def typesMatch (ctx : USize) (wildcards : Bool) (lhs rhs : UInt32) : Bool :=
  typesMatchOnPath emptyPairPath ctx wildcards lhs rhs

-- @describe borrowedQueryScan ParserProofs.Runtime.MethodIdentity.compute ParserProofs.Runtime.MethodIdentity.readField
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

-- @describe borrowedQueryScan ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier
@[export kswiftk_lean_nominal_invoke_select_tier]
def selectTier (context : USize) : IO UInt64 := do
  let selected ← select fun tier => do
    match (← readTier context (tierCode tier)).toNat with
    | 0 => pure .empty
    | 1 => pure .inapplicable
    | 2 => pure .applicable
    | _ => throw (IO.userError "Invalid nominal invoke tier status")
  return selected.map (fun tier => UInt64.ofNat (tierCode tier).toNat) |>.getD 3

structure Input where
  arity : UInt64
  expected : UInt64
  hasExpected : UInt8
  acceptsUnknown : UInt8

structure Result where
  isMatch : Bool

-- Keep the raw nonzero flag semantics at the generated boundary.
-- @describe scalar ParserProofs.Runtime.NominalInvokeApplicabilityFFI.run
def run (input : Input) : Result :=
  let expectedArity := if input.hasExpected == 0 then none else some input.expected.toNat
  ⟨lambdaMatchesArity input.arity.toNat expectedArity (input.acceptsUnknown != 0)⟩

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
