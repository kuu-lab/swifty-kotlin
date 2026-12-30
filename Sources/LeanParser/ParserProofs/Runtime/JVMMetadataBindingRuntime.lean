import ParserProofs.JVMMetadataPlans

set_option warningAsError true

section

/- Original module: JVMMetadataFunctionPlansRuntime. -/

namespace ParserProofs.Runtime.JVMMetadataContract

structure Input where
  calls : Array UInt64
  parameterCount : UInt64
  condition : UInt64

structure Output where
  effects : Array UInt64

private def decodeCalls : List UInt64 → List (Nat × Nat)
  | parameter :: kind :: rest => (parameter.toNat, kind.toNat) :: decodeCalls rest
  | _ => []

private def encodeEffect : ParserProofs.JVMMetadataContract.Effect → List UInt64
  | .normalReturn parameter => [parameter.toUInt64, 3]
  | .callsInPlace parameter kind => [parameter.toUInt64, kind.toUInt64]

-- @describe word ParserProofs.Runtime.JVMMetadataContract.run
def run (input : Input) : Output :=
  let effects := ParserProofs.JVMMetadataContract.plan input.parameterCount.toNat input.condition.toNat
    (decodeCalls input.calls.toList)
  ⟨(effects.flatMap encodeEffect).toArray⟩

end ParserProofs.Runtime.JVMMetadataContract

namespace ParserProofs.Runtime.JVMMetadataFunctionLayout

open ParserProofs.JVMMetadataFunctionLayout

structure LayoutInput where
  contextCount : UInt64
  valueCount : UInt64
  hasReceiver : Bool
  isSuspend : Bool

structure LayoutResult where
  arity : UInt64
  flags : UInt64
  extensionAnnotation : Bool
  contextAnnotation : Bool
  argumentGroups : Array UInt64

-- @describe word ParserProofs.Runtime.JVMMetadataFunctionLayout.run
def run (input : LayoutInput) : LayoutResult :=
  ⟨(arity input.contextCount.toNat input.valueCount.toNat input.hasReceiver input.isSuspend).toUInt64,
   flags input.isSuspend, input.hasReceiver, input.contextCount != 0,
   ((argumentGroups input.hasReceiver input.isSuspend).map ArgumentGroup.code).toArray⟩

end ParserProofs.Runtime.JVMMetadataFunctionLayout

end

section

/- Original module: JVMMetadataRuntime. -/

namespace ParserProofs.Runtime.JVMClassSignatureScan

open ParserProofs.JVMClassSignature

structure Input where
  bytes : ByteArray

structure Result where
  valid : UInt8
  spans : Array UInt64

private def encode (words : Array UInt64) : Part → Array UInt64
  | .parameter start stop => words.push 0 |>.push (UInt64.ofNat start)
      |>.push (UInt64.ofNat stop) |>.push 0
  | .bound start stop => words.push 1 |>.push (UInt64.ofNat start)
      |>.push (UInt64.ofNat stop) |>.push 0
  | .supertype start stop firstArguments => words.push 2 |>.push (UInt64.ofNat start)
      |>.push (UInt64.ofNat stop) |>.push (UInt64.ofNat (firstArguments.getD 0))

-- @describe word ParserProofs.Runtime.JVMClassSignatureScan.run
def run (input : Input) : Result :=
  match scan input.bytes with
  | none => ⟨0, #[]⟩
  | some result => ⟨1, result.parts.foldl encode #[]⟩

end ParserProofs.Runtime.JVMClassSignatureScan

namespace ParserProofs.Runtime.JVMMetadataIndexedTypesFFI

open JVMMetadataIndexedTypes

@[extern "kswiftk_lean_jvm_metadata_type_load"]
opaque loadNode (context : USize) (reference : UInt64) : IO UInt64

@[extern "kswiftk_lean_jvm_metadata_type_child"]
opaque readChild (context index : USize) : IO UInt64

@[extern "kswiftk_lean_jvm_metadata_type_finish"]
opaque finishNode (context : USize) (reference : UInt64) (nullable : Bool) : IO Bool

def decodeReference (raw : UInt64) : Reference :=
  if raw.toNat < 2 ^ 63 then .indexed raw.toNat
  else .inline raw.toNat

def encodeReference : Reference → UInt64
  | .indexed id | .inline id => UInt64.ofNat id

theorem referenceRoundTrip (raw : UInt64) : encodeReference (decodeReference raw) = raw := by
  unfold decodeReference
  split <;> simp [encodeReference]

def loadShape (context : USize) (reference : Reference) : OptionT IO (Shape UInt64) := do
  let raw := encodeReference reference
  let header ← loadNode context raw
  if header == UInt64.ofNat (UInt64.size - 1) then
    failure
  else
    let children ← (List.range (header.toNat / 2)).mapM fun index =>
      decodeReference <$> readChild context index.toUSize
    pure ⟨raw, header.toNat % 2 == 1, children⟩

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.expandFromSwift ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.loadNode ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.readChild ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.finishNode
@[export kswiftk_lean_jvm_metadata_type_expand]
def expandFromSwift (context : USize) (root : UInt64) (tableSize firstNullable : USize) : IO Bool := do
  let result ← (expand (loadShape context)
    (fun raw nullable (_ : List Unit) => do
      if ← finishNode context raw nullable then pure () else failure)
    tableSize.toNat firstNullable.toNat maxDepth [] (decodeReference root)).run
  pure result.isSome

end ParserProofs.Runtime.JVMMetadataIndexedTypesFFI

namespace ParserProofs.Runtime.JVMMetadataMemberSignature

structure Input where
  flags : UInt32
  hasReceiver : Bool

structure Result where
  eligibility : ParserProofs.JVMMetadataMemberSignature.Eligibility

-- @describe scalar ParserProofs.Runtime.JVMMetadataMemberSignature.run
def run (input : Input) : Result :=
  ⟨ParserProofs.JVMMetadataMemberSignature.eligibility input.flags input.hasReceiver⟩

end ParserProofs.Runtime.JVMMetadataMemberSignature

namespace ParserProofs.Runtime.JVMMetadataStringTable

open ParserProofs.JVMMetadataStrings

private def readRaw (input : Array Nat) (count : Nat) : Option (Array (Array UInt16) × Nat) := do
  let mut offset := 2
  let mut strings := #[]
  for _ in [:count] do
    let length ← input[offset]?
    let endOffset := offset + 1 + length
    if input.size < endOffset then return ← none
    let units := (input.extract (offset + 1) endOffset).map UInt16.ofNat
    strings := strings.push units
    offset := endOffset
  return (strings, offset)

private def optional : Nat → Option Nat
  | 0 => none
  | n + 1 => some n

private def readRecords (input : Array Nat) (start count : Nat) : Option (List Record) := do
  let mut offset := start
  let mut records := []
  for _ in [:count] do
    let literalLength ← optional <$> input[offset + 7]?
    let literalStart := offset + 8
    let endOffset := literalStart + literalLength.getD 0
    if input.size < endOffset then return ← none
    let record : Record := {
      count := input[offset]!
      predefined := optional input[offset + 1]!
      operation := input[offset + 2]!
      substring := Prod.mk <$> optional input[offset + 3]! <*> optional input[offset + 4]!
      replacement := Prod.mk <$> optional input[offset + 5]! <*> optional input[offset + 6]!
      literal := literalLength.map fun _ => ⟨(input.extract literalStart endOffset).map UInt8.ofNat⟩
    }
    records := record :: records
    offset := endOffset
  if offset != input.size then none else some records.reverse

-- Input: d2 count, record count, length-prefixed UTF-16 d2 strings, and records.
-- Records carry range, predefined index, operation, substring and replacement pairs,
-- and a length-prefixed UTF-8 literal. Optional words are biased by one so zero means absent.
-- Output: a flag and a length-prefixed UTF-16 string per resolved name.
private def compute (input : Array Nat) : Option (Array Nat) := do
  let rawCount ← input[0]?
  let recordCount ← input[1]?
  let (strings, offset) ← readRaw input rawCount
  let records ← readRecords input offset recordCount
  let names ← resolve strings records
  return names.foldl (fun words name =>
    name.units.foldl (fun output unit => output.push unit.toNat)
      ((words.push (if name.replaceNestedSeparator then 1 else 0)).push name.units.size)
  ) #[]

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  names : Array UInt64

-- @describe word ParserProofs.Runtime.JVMMetadataStringTable.run
def run (input : Input) : Result :=
  match compute (input.words.map UInt64.toNat) with
  | some names => ⟨true, names.map UInt64.ofNat⟩
  | none => ⟨false, #[]⟩

end ParserProofs.Runtime.JVMMetadataStringTable

namespace ParserProofs.Runtime.JVMMetadataPredefinedBound

structure Input where
  reserved : Bool

structure Result where
  maxUnits : UInt32

-- @describe scalar ParserProofs.Runtime.JVMMetadataPredefinedBound.run
def run (_input : Input) : Result :=
  ⟨UInt32.ofNat ParserProofs.JVMMetadataStrings.predefinedStringMaxUnits⟩

end ParserProofs.Runtime.JVMMetadataPredefinedBound


/-
Record-shaped JVM value-class method-name hash suffix for the generated scan
binding. Input words `[byteCount, byte0, ...]`; the seven ASCII suffix bytes
are emitted in the trailing array. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.JVMNameHash

open ParserProofs.JVMNameHash

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  bytes : Array UInt64

-- @describe word ParserProofs.Runtime.JVMNameHash.run
def run (input : Input) : Result :=
  let values := input.words.toList
  if input.words.size < 1 then
    ⟨0, #[]⟩
  else
    let count := (values.getD 0 0).toNat
    if input.words.size < 1 + count then
      ⟨0, #[]⟩
    else
      let bytes := (List.range count).map fun i =>
        (values.getD (1 + i) 0).toUInt8
      let suffix := jhSuffix bytes
      if suffix.length != 7 then
        ⟨0, #[]⟩
      else
        ⟨1, (suffix.map fun byte => byte.toNat.toUInt64).toArray⟩

end ParserProofs.Runtime.JVMNameHash

end
