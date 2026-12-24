import ParserProofs.GeneratedEnumCodes
import ParserProofs.SemaObjectsVisibility

set_option warningAsError true


-- Original module: ParserProofs.Runtime.CallsInPlacePromotionFFI


namespace ParserProofs.Runtime.CallsInPlacePromotionFFI

open ParserProofs.CallsInPlacePromotion

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private abbrev Reader := ReaderT (Array UInt64) (StateT Nat Option)

private def word : Reader UInt64 := do
  let words ← read
  let index ← get
  let value ← words[index]?
  set (index + 1)
  return value

private def counted (element : Reader α) : Reader (List α) := do
  let count := (← word).toNat
  let remaining := (← read).size - (← get)
  guard (count ≤ remaining)
  let mut reversed := []
  for _ in [:count] do
    reversed := (← element) :: reversed
  return reversed.reverse

-- Safe-call bit, parameter symbols, (argument index, parameter index) pairs,
-- (parameter symbol, invocation kind) pairs, and a capture list per argument.
-- Each list has a leading count. Output words are the distinct candidate symbols.
private def readCall : Reader Call := do
  let safe ← word
  guard (safe ≤ 1)
  let parameters ← counted word
  let bindings ← counted do
    return ⟨(← word).toNat, (← word).toNat⟩
  let effects ← counted do
    let symbol ← word
    let kind ← match ← word with
      | 0 => pure InvocationKind.unknown
      | 1 => pure InvocationKind.atMostOnce
      | 2 => pure InvocationKind.atLeastOnce
      | 3 => pure InvocationKind.exactlyOnce
      | _ => failure
    return ⟨symbol, kind⟩
  let initialized ← counted (counted word)
  return ⟨safe == 1, parameters, bindings, effects, initialized.toArray⟩

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  symbols : Array UInt64

private def plan (words : Array UInt64) : Option (List UInt64) := do
  let (call, consumed) ← (readCall.run words).run 0
  guard (consumed == words.size)
  return candidates call

-- @describe word ParserProofs.Runtime.CallsInPlacePromotionFFI.run
def run (input : Input) : Result :=
  match plan input.words with
  | none => ⟨false, #[]⟩
  | some result => ⟨true, result.toArray⟩

@[export kswiftk_lean_calls_in_place_promotion_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let words := (List.range inputCount.toNat).toArray.map fun index =>
    readInput context index.toUInt64
  let some result := plan words | return 0xffffffffffffffff
  for (symbol, index) in result.zipIdx do
    writeOutput context index.toUInt64 symbol
  return result.length.toUInt64

end ParserProofs.Runtime.CallsInPlacePromotionFFI

-- Original module: ParserProofs.Runtime.DeclarationVisibilityPlan

/-
Record-shaped declaration visibility modifier plan for the generated scalar binding.
-/

namespace ParserProofs.Runtime.DeclarationVisibilityPlan

open ParserProofs.DeclarationVisibility
open ParserProofs.GeneratedEnumCodes

structure Input where
  mask : UInt8

structure Result where
  packed : UInt64

def encode : Visibility → UInt8
  | .publicScope => UInt8.ofNat (swiftVisibilityPublic + 1)
  | .privateScope => UInt8.ofNat (swiftVisibilityPrivate + 1)
  | .internalScope => UInt8.ofNat (swiftVisibilityInternal + 1)
  | .protectedScope => UInt8.ofNat (swiftVisibilityProtected + 1)

def decodeModifiers (mask : UInt8) : Modifiers :=
  { hasPublic := mask &&& 1 != 0
    hasPrivate := mask &&& 4 != 0
    hasInternal := mask &&& 2 != 0
    hasProtected := mask &&& 8 != 0 }

def packConflicts : List (Visibility × Visibility) → UInt64
  | [] => 0
  | (name, partner) :: rest =>
    (encode name).toUInt64 ||| ((encode partner).toUInt64 <<< 4) ||| (packConflicts rest <<< 8)

-- @describe word ParserProofs.Runtime.DeclarationVisibilityPlan.run
def run (input : Input) : Result :=
  let modifiers := decodeModifiers input.mask
  ⟨(encode (declaredVisibility modifiers)).toUInt64 ||| (packConflicts (conflicts modifiers) <<< 8)⟩

end ParserProofs.Runtime.DeclarationVisibilityPlan

-- Original module: ParserProofs.Runtime.DeprecationSeverity


namespace ParserProofs.Runtime.DeprecationSeverity

structure ScanInput where
  apiVersion : UInt64
  explicitLevel : UInt64
  thresholdsPresent : UInt64
  warningSince : UInt64
  errorSince : UInt64
  hiddenSince : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.DeprecationSeverity.run
def run (input : ScanInput) : ScanResult :=
  ⟨#[UInt64.ofNat (ParserProofs.DeprecationSeverity.chooseSeverity
    input.apiVersion.toNat input.explicitLevel.toNat input.thresholdsPresent.toNat
    input.warningSince.toNat input.errorSince.toNat input.hiddenSince.toNat)]⟩

end ParserProofs.Runtime.DeprecationSeverity

-- Original module: ParserProofs.Runtime.EntryPointArgumentShape


namespace ParserProofs.Runtime.EntryPointArgumentShape

open ParserProofs.EntryPointArgumentShape

structure Decision where
  accepted : Bool
  takesArguments : Bool

-- @describe word ParserProofs.Runtime.EntryPointArgumentShape.run
def run (input : Input) : Decision :=
  match resolve input with
  | some .noArguments => ⟨true, false⟩
  | some .stringArray => ⟨true, true⟩
  | none => ⟨false, false⟩

end ParserProofs.Runtime.EntryPointArgumentShape

-- Original module: ParserProofs.Runtime.EntryPointSelection


namespace ParserProofs.Runtime.EntryPointSelection

open ParserProofs.EntryPointSelection

structure ScanInput where
  bytes : ByteArray
  hasExplicit : UInt64
  candidateCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.EntryPointSelection.run
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  let explicit : Option (List UInt8) :=
    match bytes with
    | lo :: hi :: rest =>
      let length := uint16 lo hi
      if input.hasExplicit == 1 then some (rest.take length) else none
    | _ => none
  let explicitLength :=
    match bytes with
    | lo :: hi :: _ => uint16 lo hi
    | _ => 0
  let candidateBytes := (bytes.drop 2).drop explicitLength
  let candidates := parseCandidates candidateBytes input.candidateCount.toNat
  match choose candidates explicit with
  | some index => ⟨#[1, UInt64.ofNat index]⟩
  | none => ⟨#[0, 0]⟩

end ParserProofs.Runtime.EntryPointSelection

-- Original module: ParserProofs.Runtime.JvmOverloadsPlan

/-
Byte-array @JvmOverloads parameter planning for the generated word binding.
-/

namespace ParserProofs.Runtime.JvmOverloadsPlan

structure ScanInput where
  bytes : ByteArray
  parameterCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.JvmOverloadsPlan.run
def run (input : ScanInput) : ScanResult :=
  let words : List UInt64 := (ParserProofs.JvmOverloadsPlan.encodeOverloadPlans ((input.bytes.toList).take input.parameterCount.toNat)).map UInt64.ofNat
  ⟨words.toArray⟩

end ParserProofs.Runtime.JvmOverloadsPlan

-- Original module: ParserProofs.Runtime.ObjectLiteralMemberRanges

/-
Record-shaped object-literal member range scan for the generated binding.
Input is `[tokenCount, rangeCount, range start/end pairs..., token classes...]`;
the trailing array reproduces the original `[count, (start, end)...]` encoding.
Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.ObjectLiteralMemberRanges

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def omReadRanges : List Nat → List OMRange
  | startIndex :: endIndex :: rest =>
    { startIndex := startIndex, endIndex := endIndex } :: omReadRanges rest
  | _ => []

-- @describe word ParserProofs.Runtime.ObjectLiteralMemberRanges.run
def run (input : Input) : Result :=
  let vals := input.words
  if vals.size < 2 then ⟨0, #[]⟩
  else
    let wordAt := fun index => (vals.getD index 0).toNat
    let tokenCount := wordAt 0
    let rangeCount := wordAt 1
    let expected := 2 + rangeCount * 2 + tokenCount
    if vals.size < expected then ⟨0, #[]⟩
    else
      let rangeWords := (List.range (rangeCount * 2)).map fun i => wordAt (2 + i)
      let tokens := (List.range tokenCount).map fun i => wordAt (2 + rangeCount * 2 + i)
      let ranges := omObjectLiteralMemberRanges tokens (omReadRanges rangeWords)
      let encoded : List UInt64 := UInt64.ofNat ranges.length :: ranges.flatMap fun range =>
        [UInt64.ofNat range.startIndex, UInt64.ofNat range.endIndex]
      ⟨1, encoded.toArray⟩

end ParserProofs.Runtime.ObjectLiteralMemberRanges

-- Original module: ParserProofs.Runtime.ObjectLiteralOperatorInheritanceFFI


set_option warningAsError true

namespace ParserProofs.Runtime.ObjectLiteralOperatorInheritanceFFI

open ParserProofs.ObjectLiteralOperatorInheritance

@[extern "kswiftk_lean_object_literal_operator_parent"]
opaque readParent (context : USize) (owner : UInt32) (index : UInt64) : IO UInt64

@[extern "kswiftk_lean_object_literal_operator_candidate"]
opaque readCandidate (context : USize) (owner name : UInt32) (index : UInt64) (field : UInt8) :
    IO UInt64

private def appendParents (context : USize) (stack : Array UInt32) (owner : UInt32)
    (index : UInt64) : IO (Array UInt32) := do
  let parent ← readParent context owner index
  if parent > 0xffffffff then return stack
  if nextInRange : index < 0xffffffffffffffff then
    appendParents context (stack.push parent.toUInt32) owner (index + 1)
  else
    -- The Swift callback only indexes an Array and returns the sentinel at its end.
    -- A conforming scan cannot exhaust the UInt64 index space.
    return stack.push parent.toUInt32
termination_by UInt64.size - index.toNat
decreasing_by
  simp only [UInt64.toNat_add]
  have indexLt : index.toNat < 0xffffffffffffffff :=
    UInt64.lt_iff_toNat_lt.mp nextInRange
  have nextInRange' : index.toNat + 1 < 2 ^ 64 := by omega
  change UInt64.size - ((index.toNat + 1) % 2 ^ 64) < UInt64.size - index.toNat
  rw [Nat.mod_eq_of_lt nextInRange']
  change 2 ^ 64 - (index.toNat + 1) < 2 ^ 64 - index.toNat
  omega

private def headerAt (context : USize) (owner name : UInt32) (index : UInt64) :
    IO (Option CandidateHeader) := do
  let header ← readCandidate context owner name index 0
  if header == 0xffffffffffffffff then return none
  return some {
    name := (header >>> 2).toUInt32
    isFunction := header &&& 1 == 1
    isOperator := header &&& 2 == 2
  }

@[export kswiftk_lean_object_literal_inherits_operator]
def compute (context : USize) (owner name : UInt32) (arity : UInt64) : IO UInt64 := do
  return if ← inheritsOperator
    (fun stack owner => appendParents context stack owner 0)
    (headerAt context)
    (fun owner name index => readCandidate context owner name index 1)
    (fun owner name index => readCandidate context owner name index 2)
    owner name arity
  then 1 else 0

end ParserProofs.Runtime.ObjectLiteralOperatorInheritanceFFI

-- Original module: ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI


namespace ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI

open ParserProofs.ObjectLiteralOuterReceivers

@[extern "kswiftk_lean_object_outer_read"]
opaque read (context : USize) (operation : UInt8) (value : UInt32) : IO UInt64

@[extern "kswiftk_lean_object_outer_emit"]
opaque emit (context : USize) (kind : UInt8) (value : UInt32) : IO Unit

private def decodeSymbol (value : UInt64) : Option UInt32 :=
  if value.toNat < UInt32.size then some (UInt32.ofNat value.toNat) else none

private def readRow (context : USize) (operation : UInt8) (owner : UInt32) : IO (List UInt32) := do
  let count ← read context operation owner
  let mut row := []
  for index in [:count.toNat] do
    let value ← read context 4 (UInt32.ofNat index)
    row := UInt32.ofNat value.toNat :: row
  return row.reverse

@[export kswiftk_lean_object_outer_compute]
def compute (context : USize) (enclosing implicit : UInt64) : IO Unit := do
  let graph : ReadGraph IO := {
    facts := fun symbol => do
      let flags ← read context 0 symbol
      return ⟨flags &&& 1 != 0, flags &&& 2 != 0, flags &&& 4 != 0, flags &&& 8 != 0⟩
    parent := fun symbol => decodeSymbol <$> read context 1 symbol
    supertypes := readRow context 2
    registeredChildren := readRow context 3
  }
  let write : CaptureKind → UInt32 → IO Unit := fun kind symbol => emit context (match kind with
    | .outerClass => 0
    | .immutableProperty => 1
    | .mutableProperty => 2) symbol
  plan graph write (decodeSymbol enclosing) (decodeSymbol implicit)

end ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI

-- Original module: ParserProofs.Runtime.OptInFirstDiagnostics

/-
Byte-array first-diagnostic selection for the generated word binding.
-/

namespace ParserProofs.Runtime.OptInFirstDiagnostics

structure ScanInput where
  bytes : ByteArray
  requirementCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.OptInFirstDiagnostics.run
def run (input : ScanInput) : ScanResult :=
  let plan := ParserProofs.OptInFirstDiagnostics.choose input.bytes.toList input.requirementCount.toNat
  ⟨((UInt64.ofNat (plan.length / 2)) :: plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.OptInFirstDiagnostics

-- Original module: ParserProofs.Runtime.OptInMarkerNames


namespace ParserProofs.Runtime.OptInMarkerNames

structure Input where
  bytes : ByteArray

structure Result where
  valid : Bool
  byteCount : UInt64
  packedBytes : Array UInt64

private def pack (bytes : ByteArray) : Array UInt64 := Id.run do
  let mut words := #[]
  let mut word : UInt64 := 0
  for i in [:bytes.size] do
    word := word ||| (bytes[i]!.toUInt64 <<< UInt64.ofNat (8 * (i % 8)))
    if i % 8 == 7 then
      words := words.push word
      word := 0
  if bytes.size % 8 != 0 then words := words.push word
  return words

-- Swift supplies valid UTF-8. Captured names contain only ASCII identifier
-- characters and dots, so newline separates the output names.
-- @describe word ParserProofs.Runtime.OptInMarkerNames.run
def run (input : Input) : Result :=
  match String.fromUTF8? input.bytes with
  | none => ⟨false, 0, #[]⟩
  | some text =>
    let names := ("\n".intercalate (ParserProofs.OptInMarkerNames.markerNames text).toList).toUTF8
    if names.size > input.bytes.size then ⟨false, 0, #[]⟩
    else ⟨true, names.size.toUInt64, pack names⟩

end ParserProofs.Runtime.OptInMarkerNames

-- Original module: ParserProofs.Runtime.TestSuiteHooksFFI


namespace ParserProofs.Runtime.TestSuiteHooksFFI

open ParserProofs.TestSuiteHooks

/- Input flags by method index: bit 0 = declared, bit 1 = private, bit 2 = BeforeClass,
   bit 3 = AfterClass. Output words are [beforeCount, beforeIndices..., afterIndices...]. -/
@[extern "kswiftk_lean_test_suite_hook_flags"]
opaque readFlags (context index : USize) : UInt8

@[extern "kswiftk_lean_test_suite_hook_name_lt"]
opaque nameLT (context lhs rhs : USize) : Bool

@[extern "kswiftk_lean_test_suite_hook_write"]
opaque write (context : USize) (value : UInt64) : IO Unit

@[export kswiftk_lean_test_suite_hooks_compute]
def compute (context count : USize) (hasSuite : Bool) : IO UInt64 := do
  let hooks := (List.range count.toNat).map fun index =>
    let flags := readFlags context index.toUSize
    ⟨index, flags &&& 1 != 0, flags &&& 2 != 0, flags &&& 4 != 0, flags &&& 8 != 0⟩
  let (before, after) := plan hasSuite (fun lhs rhs => nameLT context lhs.toUSize rhs.toUSize) hooks
  write context before.length.toUInt64
  for index in before do
    write context index.toUInt64
  for index in after do
    write context index.toUInt64
  return (1 + before.length + after.length).toUInt64

end ParserProofs.Runtime.TestSuiteHooksFFI
