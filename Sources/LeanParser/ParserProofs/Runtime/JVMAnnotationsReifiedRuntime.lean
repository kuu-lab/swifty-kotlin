import BackendProofs.JVMAnnotationsReified
import Init.Data.SInt.Basic
import BackendProofs.JVMConstantToReified

set_option warningAsError true

/-
Word-array JVM annotation-constructor argument mapping for the generated typed
binding.  Input words are parameter-symbol presence bits followed by one
three-word row per argument: explicit-binding flag, binding parameter, spread
flag.
-/

namespace ParserProofs.Runtime.JVMAnnotationArgumentMapping

structure ScanInput where
  words : Array UInt64
  argumentCount : UInt64
  valueParameterCount : UInt64

structure ScanResult where
  words : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def isFlag (word : UInt64) : Bool :=
  word == 0 || word == 1

private def validInput (words : Array UInt64) (argumentCount parameterCount : Nat) : Bool :=
  words.size == parameterCount + 3 * argumentCount
    && (List.range parameterCount).all (fun index => isFlag (wordAt words index))
    && (List.range argumentCount).all (fun index =>
      let base := parameterCount + 3 * index
      isFlag (wordAt words base) && isFlag (wordAt words (base + 2)))

private def decodeParameters (words : Array UInt64) (parameterCount : Nat) : List Bool :=
  (List.range parameterCount).map (fun index => wordAt words index == 1)

private def decodeArguments (words : Array UInt64) (parameterCount argumentCount : Nat) :
    List ParserProofs.JVMAnnotationArgumentMapping.Argument :=
  (List.range argumentCount).map fun index =>
    let base := parameterCount + 3 * index
    { hasBinding := wordAt words base == 1
      bindingParameter := (wordAt words (base + 1)).toNat
      spread := wordAt words (base + 2) == 1 }

private def reasonCode : ParserProofs.JVMAnnotationArgumentMapping.InvalidReason → UInt64
  | .spread => 1
  | .outOfRange => 2
  | .duplicate => 3
  | .missingSymbol => 4

private def encodeRow : ParserProofs.JVMAnnotationArgumentMapping.Row → List UInt64
  | .valid parameter => [1, UInt64.ofNat parameter, 0]
  | .invalid parameter reason => [0, UInt64.ofNat parameter, reasonCode reason]

private def encodeRows (rows : List ParserProofs.JVMAnnotationArgumentMapping.Row) : List UInt64 :=
  rows.flatMap encodeRow

-- @describe word ParserProofs.Runtime.JVMAnnotationArgumentMapping.run
def run (input : ScanInput) : ScanResult :=
  let argumentCount := input.argumentCount.toNat
  let parameterCount := input.valueParameterCount.toNat
  if !validInput input.words argumentCount parameterCount then
    ⟨#[]⟩
  else
    let parameters := decodeParameters input.words parameterCount
    let arguments := decodeArguments input.words parameterCount argumentCount
    let rows := ParserProofs.JVMAnnotationArgumentMapping.plan parameters arguments
    let complete := rows.length == arguments.length && rows.all ParserProofs.JVMAnnotationArgumentMapping.Row.isValid
    let encoded : List UInt64 :=
      [if complete then 1 else 0, UInt64.ofNat rows.length] ++ encodeRows rows
    ⟨encoded.toArray⟩

end ParserProofs.Runtime.JVMAnnotationArgumentMapping

namespace ParserProofs.Runtime.JVMAnnotationPrimitive

structure Input where
  sourceTag : UInt8
  targetTag : UInt8
  isTaggedIntegral : UInt8
  intBits : UInt32

structure Result where
  decision : UInt8

/- The input tags are JVM annotation element_value tags. The result is 0 (reject),
   1 (keep), 2 (widen to Long), or the tag to attach to an Int payload. -/
private def narrow (tag : UInt8) (number lower upper : Int) : UInt8 :=
  if lower ≤ number ∧ number ≤ upper then tag else 0

def decideConstant (sourceTag targetTag : UInt8) (number : Int) : UInt8 :=
  match sourceTag, targetTag with
  | 73, 66 => narrow 66 number (-128) 127
  | 73, 67 => narrow 67 number 0 65535
  | 73, 83 => narrow 83 number (-32768) 32767
  | 73, 74 => 2
  | 73, 73 | 74, 74 | 70, 70 | 68, 68 | 90, 90 | 115, 115 => 1
  | _, _ => 0

-- @describe scalar ParserProofs.Runtime.JVMAnnotationPrimitive.run
def run (input : Input) : Result :=
  ⟨match input.isTaggedIntegral with
  | 0 => decideConstant input.sourceTag input.targetTag input.intBits.toInt32.toInt
  | 1 =>
    match input.sourceTag, input.targetTag with
    | 66, 66 | 67, 67 | 83, 83 => 1
    | _, _ => 0
  | _ => 0⟩

theorem int_to_byte_iff (number : Int) :
    decideConstant 73 66 number = 66 ↔ -128 ≤ number ∧ number ≤ 127 := by
  by_cases h : -128 ≤ number ∧ number ≤ 127 <;> simp [decideConstant, narrow, h]

theorem int_to_char_iff (number : Int) :
    decideConstant 73 67 number = 67 ↔ 0 ≤ number ∧ number ≤ 65535 := by
  by_cases h : 0 ≤ number ∧ number ≤ 65535 <;> simp [decideConstant, narrow, h]

theorem int_to_short_iff (number : Int) :
    decideConstant 73 83 number = 83 ↔ -32768 ≤ number ∧ number ≤ 32767 := by
  by_cases h : -32768 ≤ number ∧ number ≤ 32767 <;> simp [decideConstant, narrow, h]

theorem int_to_long (bits : UInt32) : (run ⟨73, 74, 0, bits⟩).decision = 2 := rfl

end ParserProofs.Runtime.JVMAnnotationPrimitive

namespace ParserProofs.Runtime.JVMAnnotationProxyOrder

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  order : Array UInt64

-- Input starts with the member count. Each member is either 0 for required, or
-- a UTF-16 length plus one followed by its code units. Output is a permutation
-- of the zero-based input indices.
private def memberOrder (limit : Nat) (wordAt : Nat → Option UInt64) : Option (List Nat) := do
  let count := (← wordAt 0).toNat
  guard (count < limit)
  let mut cursor := 1
  let mut names := []
  for _ in [0:count] do
    let marker := (← wordAt cursor).toNat
    cursor := cursor + 1
    if marker == 0 then
      names := none :: names
    else
      let endIndex := cursor + (marker - 1)
      guard (endIndex ≤ limit)
      let mut units := []
      for index in [cursor:endIndex] do
        let word ← wordAt index
        guard (word ≤ 65535)
        units := word.toUInt16 :: units
      names := some units.reverse :: names
      cursor := endIndex
  guard (cursor == limit)
  return ParserProofs.JVMAnnotationProxyOrder.memberOrder names.reverse

-- @describe word ParserProofs.Runtime.JVMAnnotationProxyOrder.run
def run (input : Input) : Result :=
  match memberOrder input.words.size (fun index => input.words[index]?) with
  | none => ⟨false, #[]⟩
  | some order => ⟨true, (order.map UInt64.ofNat).toArray⟩

@[export kswiftk_lean_jvm_annotation_proxy_order_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let limit := inputCount.toNat
  let some order := memberOrder limit (fun index =>
    if index < limit then some (readInput context (UInt64.ofNat index)) else none)
    | return 18446744073709551615
  for (index, position) in order.zipIdx do
    writeOutput context (UInt64.ofNat position) (UInt64.ofNat index)
  return UInt64.ofNat order.length

end ParserProofs.Runtime.JVMAnnotationProxyOrder

namespace ParserProofs.Runtime.JVMAnnotationValue

open ParserProofs.JVMAnnotationValue

@[extern "kswiftk_lean_jvm_annotation_byte_at"]
opaque byteAt (context index : USize) : UInt8

def makeInput (context count : USize) : ByteInput :=
  ⟨count.toNat, fun index => byteAt context index.toUSize⟩

-- Preorder records: 8-bit kind followed by three big-endian u2 values decoded
-- into 16-bit fields at bit offsets 8, 24 and 40. The last is the pair name index.
def encode (entry : Entry) : UInt64 :=
  entry.kind.code.toUInt64 ||| (entry.first.toUInt64 <<< 8) |||
    (entry.second.toUInt64 <<< 24) ||| (entry.name.toUInt64 <<< 40)

-- @describe borrowedQueryScan ParserProofs.Runtime.JVMAnnotationValue.compute ParserProofs.Runtime.JVMAnnotationValue.byteAt
@[export kswiftk_lean_jvm_annotation_value_compute]
def compute (context count : USize) (skip : Bool) : Option (Nat × Array UInt64) := do
  let result ← scan (makeInput context count) skip
  return (result.endOffset, result.entries.map encode)

-- @describe borrowedQueryScan ParserProofs.Runtime.JVMAnnotationValue.constantBits ParserProofs.Runtime.JVMAnnotationValue.byteAt
@[export kswiftk_lean_jvm_annotation_constant_compute]
def constantBits (context count : USize) (wide : Bool) : UInt64 :=
  let width := if wide then 8 else 4
  (bigEndian (makeInput context count) 0 width).toUInt64

end ParserProofs.Runtime.JVMAnnotationValue

/-!
Word binding for repeatable annotation grouping (KUU-4980).

Input words: `[count, id0, ...] ++ [distinctCount, container0, ...]` where
annotation descriptor ids are 1-based interned indexes, `distinctCount` is the
number of distinct descriptor ids, and the container list is indexed by
descriptor id - 1 (0 = no container). Output: validity/error classification
plus a flat item encoding: per item either `[0, index]` for a pass-through
single or `[1, memberCount, indices...]` for a container group.
-/

namespace ParserProofs.Runtime.JVMRepeatableAnnotations

open ParserProofs.JVMRepeatableAnnotations

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  error : UInt8
  errorDescriptor : UInt64
  items : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

private def encodeItems : List Item → Array UInt64 → Array UInt64
  | [], acc => acc
  | .single index :: rest, acc =>
    encodeItems rest ((acc.push 0).push (UInt64.ofNat index))
  | .container members :: rest, acc =>
    let acc := (acc.push 1).push (UInt64.ofNat members.length)
    encodeItems rest (members.foldl (fun acc member => acc.push (UInt64.ofNat member)) acc)

-- @describe word ParserProofs.Runtime.JVMRepeatableAnnotations.run
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then ⟨0, 0, 0, #[]⟩ else
  let count := (inputAt values 0).toNat
  if values.size < 1 + count + 1 then ⟨0, 0, 0, #[]⟩ else
  let ids := (List.range count).map fun index => (inputAt values (1 + index)).toNat
  let distinctCount := (inputAt values (1 + count)).toNat
  if values.size != 1 + count + 1 + distinctCount then ⟨0, 0, 0, #[]⟩ else
  if ids.any fun id => id == 0 || id > distinctCount then ⟨0, 0, 0, #[]⟩ else
  let containerOf := fun descriptor =>
    if 1 <= descriptor && descriptor <= distinctCount then
      (inputAt values (1 + count + 1 + (descriptor - 1))).toNat
    else
      0
  match plan ids containerOf with
  | .success items => ⟨1, 0, 0, encodeItems items #[]⟩
  | .failure (.missingContainer descriptor) => ⟨1, 1, UInt64.ofNat descriptor, #[]⟩
  | .failure (.explicitContainerMixed descriptor) => ⟨1, 2, UInt64.ofNat descriptor, #[]⟩

end ParserProofs.Runtime.JVMRepeatableAnnotations

namespace ParserProofs.Runtime.JVMReifiedBodyScan

open ParserProofs.JVMReifiedBody

structure Input where
  words : Array UInt64
  codeSize : UInt64

structure Result where
  status : UInt8
  sites : Array UInt64

-- @describe word ParserProofs.Runtime.JVMReifiedBodyScan.run
def run (input : Input) : Result :=
  let code := input.words.extract 0 input.codeSize.toNat
  let pool := input.words.extract input.codeSize.toNat input.words.size
  match scan code pool with
  | none => ⟨255, #[]⟩
  | some (status, sites) =>
    let tag := match status with
      | .noReification => 0
      | .supported => 1
      | .invalidMarker => 2
      | .classReification => 3
      | .invokeDynamic => 4
    let words := sites.flatMap fun site =>
      [site.start.toUInt64, site.endPC.toUInt64, site.operation.toInt64.toUInt64,
       site.identifier.toUInt64, site.placeholderOpcode.toUInt64]
    ⟨tag, words.toArray⟩

end ParserProofs.Runtime.JVMReifiedBodyScan

namespace ParserProofs.Runtime.JVMReifiedType

open ParserProofs.JVMReifiedType

structure DecisionInput where
  shape : Shape

structure DecisionResult where
  step : Step

-- @describe scalar ParserProofs.Runtime.JVMReifiedType.run
def run (input : DecisionInput) : DecisionResult :=
  ⟨decide input.shape⟩

end ParserProofs.Runtime.JVMReifiedType
