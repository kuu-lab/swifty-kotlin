import ParserProofs.LinkageAndOverridePlans
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

section

/- Original module: KlibLinkageRuntime. -/

/-
Record-shaped klib compatibility decision for the generated scan binding.
Input layout: [abiPresent, abiCount, abiUnits..., sigPresent, sigCount, sigUnits...].
-/

namespace ParserProofs.Runtime.KlibCompatibility

open ParserProofs.KlibCompatibility

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  reason : UInt64

private def readSection (words : Array UInt64) (start : Nat) : Option (List Nat) × Nat :=
  let present := words[start]!
  let count := (words[start + 1]!).toNat
  let units := ((List.range count).map fun i => words[start + 2 + i]!.toNat)
  (if present == 0 then none else some units, start + 2 + count)

-- @describe word ParserProofs.Runtime.KlibCompatibility.run
def run (input : Input) : Result :=
  let (abi, afterAbi) := readSection input.words 0
  let (signatures, _) := readSection input.words afterAbi
  match compatibilityDecision abi signatures with
  | .supported => ⟨0, 0⟩
  | .missingAbi => ⟨1, 1⟩
  | .invalidAbi => ⟨1, 2⟩
  | .unsupportedAbi => ⟨1, 3⟩
  | .unsupportedSignatures => ⟨1, 4⟩

end ParserProofs.Runtime.KlibCompatibility

namespace ParserProofs.Runtime.KlibCompatibilityFFI

open ParserProofs.KlibCompatibility

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def readUnits (context : USize) (start count : Nat) : IO (List Nat) := do
  let mut units := []
  for index in List.range count do
    let word := readInput context (UInt64.ofNat (start + index))
    if word > 65535 then
      throw (IO.userError "klib compatibility input is not UTF-16")
    units := word.toNat :: units
  return units.reverse

private def readOptionalUnits (context : USize) (start : Nat) : IO (Option (List Nat) × Nat) := do
  let present := readInput context (UInt64.ofNat start)
  let count := (readInput context (UInt64.ofNat (start + 1))).toNat
  let units ← readUnits context (start + 2) count
  return (if present == 0 then none else some units, start + 2 + count)

/-- Input is `[present, length, utf16 units...]` for `abi_version` followed by the
    same encoding for `ir_signature_versions`. Output is `[0]` for supported or
    `[1, reason]` for unsupported, where reason is missing ABI=1, invalid ABI=2,
    unsupported ABI=3, and unsupported signatures=4. -/
@[export kswiftk_lean_klib_compatibility_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 4 then return failure
  let (abi, afterAbi) ← readOptionalUnits context 0
  if UInt64.ofNat (afterAbi + 2) > inputCount then return failure
  let (signatures, afterSignatures) ← readOptionalUnits context afterAbi
  if UInt64.ofNat afterSignatures != inputCount then return failure
  match compatibilityDecision abi signatures with
  | .supported => writeAll context [0]
  | .missingAbi => writeAll context [1, 1]
  | .invalidAbi => writeAll context [1, 2]
  | .unsupportedAbi => writeAll context [1, 3]
  | .unsupportedSignatures => writeAll context [1, 4]

-- Input is [allowsSuffix, projected ASCII graphemes...]. Output is [] on parse
-- failure or [major, minor, patch] on success.
@[export kswiftk_lean_klib_manifest_version_compute]
def computeManifestVersion (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount == 0 then return 18446744073709551615
  let allowsSuffix := readInput context 0 != 0
  let units ← readUnits context 1 (inputCount.toNat - 1)
  match parseVersion allowsSuffix units with
  | none => return 0
  | some version =>
    writeAll context [UInt64.ofNat version.major, UInt64.ofNat version.minor, UInt64.ofNat version.patch]

end ParserProofs.Runtime.KlibCompatibilityFFI


namespace ParserProofs.Runtime.KlibManifestVersion

open ParserProofs.KlibCompatibility

structure Input where
  units : Array UInt64
  allowsSuffix : Bool

structure Result where
  valid : Bool
  parsed : Bool
  major : UInt64
  minor : UInt64
  patch : UInt64

-- @describe word ParserProofs.Runtime.KlibManifestVersion.run
def run (input : Input) : Result :=
  if !input.units.all (· ≤ 65535) then ⟨false, false, 0, 0, 0⟩
  else
    match parseVersion input.allowsSuffix (input.units.toList.map UInt64.toNat) with
    | none => ⟨true, false, 0, 0, 0⟩
    | some version => ⟨true, true, version.major.toUInt64, version.minor.toUInt64, version.patch.toUInt64⟩

end ParserProofs.Runtime.KlibManifestVersion

namespace ParserProofs.Runtime.KlibDefaultInheritance

open ParserProofs.KlibDefaultInheritance

private def missing : UInt64 := UInt64.ofNat (UInt64.size - 1)

private def owners (words : Array UInt64) : Option (Array UInt64) := do
  let read := fun index : Nat => words[index]?
  let nodeCount := (← read 0).toNat
  let rootCount := (← read 1).toNat
  let total := words.size
  if total < 2 + rootCount + 5 * nodeCount then
    failure
  let mut roots := Array.emptyWithCapacity rootCount
  for index in [2:2 + rootCount] do
    let root := (← read index).toNat
    if root >= nodeCount then
      failure
    roots := roots.push root
  let mut offset := 2 + rootCount
  let mut candidates := Array.emptyWithCapacity nodeCount
  let mut signatures := Array.emptyWithCapacity nodeCount
  for _ in [:nodeCount] do
    if offset + 5 > total then
      failure
    let arity ← read offset
    let flagCount := (← read (offset + 1)).toNat
    let hasDefault := (← read (offset + 2)) != 0
    let owner ← read (offset + 3)
    let count := (← read (offset + 4)).toNat
    offset := offset + 5
    if offset + count > total || (owner != missing && owner.toNat >= nodeCount) then
      failure
    let mut bases := []
    for index in [offset:offset + count] do
      let base := (← read index).toNat
      if base >= nodeCount then
        failure
      bases := base :: bases
    offset := offset + count
    candidates := candidates.push bases.reverse
    signatures := signatures.push (if arity == missing then none else some {
      arity := arity.toNat, flagCount, hasDefault,
      knownOwner := if owner == missing then none else some owner.toNat
    })
  if offset != total then
    failure
  return (plan candidates signatures roots).map (fun owner => owner.map UInt64.ofNat |>.getD missing)

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  owners : Array UInt64

-- @describe word ParserProofs.Runtime.KlibDefaultInheritance.run
def run (input : Input) : Result :=
  match owners input.words with
  | none => ⟨false, #[]⟩
  | some values => ⟨true, values⟩

end ParserProofs.Runtime.KlibDefaultInheritance

namespace ParserProofs.Runtime.KlibDependencyOrder

-- Input: [module name ID, dependency count, dependency name IDs...] per module.
-- Output: module indices, or module count plus the flattened index of a missing edge.
private def compute (words : Array Nat) (emptyName stdlibName : Nat) (stdlibPresent : Bool) :
    Array Nat := Id.run do
  let mut modules := #[]
  let mut offset := 0
  for _ in [:words.size / 2] do
    if offset == words.size then break
    let some count := words[offset + 1]? | return #[]
    let endOffset := offset + 2 + count
    if endOffset > words.size then return #[]
    modules := modules.push ⟨words[offset]!, words.extract (offset + 2) endOffset⟩
    offset := endOffset
  if offset != words.size then return #[]
  let implicitStdlib := if stdlibPresent then some stdlibName else none
  return (ParserProofs.KlibDependencyOrder.plan modules emptyName implicitStdlib).toArray

structure Input where
  words : Array UInt64
  emptyName : UInt64
  stdlibName : UInt64
  stdlibPresent : Bool

structure Result where
  order : Array UInt64

-- @describe word ParserProofs.Runtime.KlibDependencyOrder.run
def run (input : Input) : Result :=
  ⟨(compute (input.words.map UInt64.toNat) input.emptyName.toNat
    input.stdlibName.toNat input.stdlibPresent).map UInt64.ofNat⟩

end ParserProofs.Runtime.KlibDependencyOrder

namespace ParserProofs.Runtime.KlibExternalConstructorFFI

open ParserProofs.KlibExternalConstructor

@[extern "kswiftk_lean_klib_external_constructor_read_arity"]
opaque readArity (context : USize) (candidate : UInt64) : UInt64

@[extern "kswiftk_lean_klib_external_constructor_read_compatibility"]
opaque readCompatibility (context : USize) (candidate argument : UInt64) : UInt8

@[export kswiftk_lean_klib_external_constructor_argument_storage]
def storage (hasCurrent hasPre240 : UInt8) : UInt8 :=
  match argumentStorage (hasCurrent != 0) (hasPre240 != 0) with
  | .current => 0
  | .pre240 => 1
  | .regular => 2

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.KlibExternalConstructorFFI.select ParserProofs.Runtime.KlibExternalConstructorFFI.readArity ParserProofs.Runtime.KlibExternalConstructorFFI.readCompatibility
@[export kswiftk_lean_klib_external_constructor_select]
def select (context : USize) (argumentCount candidateCount : UInt64) : UInt64 :=
  let result := selectUnique candidateCount.toNat fun candidate =>
    let arity := readArity context candidate.toUInt64
    let parameterCount := if arity == 0xFFFFFFFFFFFFFFFF then none else some arity.toNat
    applicable argumentCount.toNat parameterCount fun argument =>
      match readCompatibility context candidate.toUInt64 argument.toUInt64 with
      | 0 => .unknown
      | 1 => .subtype
      | _ => .mismatch
  match result with
  | none => 0
  | some index => (index + 1).toUInt64

end ParserProofs.Runtime.KlibExternalConstructorFFI

namespace ParserProofs.Runtime.KlibConstructorArgumentStorage

structure Input where
  hasCurrent : Bool
  hasPre240 : Bool

structure Result where
  storage : UInt8

-- @describe scalar ParserProofs.Runtime.KlibConstructorArgumentStorage.run
def run (input : Input) : Result :=
  ⟨KlibExternalConstructorFFI.storage (if input.hasCurrent then 1 else 0)
    (if input.hasPre240 then 1 else 0)⟩

end ParserProofs.Runtime.KlibConstructorArgumentStorage

end

section

/- Original module: KlibManifestFields. -/

namespace ParserProofs.Runtime.KlibManifestFields

open ParserProofs.KlibCompatibility

structure Input where
  characters : Array UInt64
  signatureLength : UInt64
  hasSignatures : Bool

structure Result where
  signatureCount : UInt64
  values : Array UInt64

private def negativeBits (digits : List Nat) : Option UInt64 := do
  guard (!digits.isEmpty)
  let mut magnitude := 0
  for d in digits do
    guard (isAsciiDigit d)
    magnitude := magnitude * 10 + (d - asciiZero)
    guard (magnitude <= decimalOverflow)
  return 0 - magnitude.toUInt64

-- Manifest fields accept Swift signed Int spellings; compatibility checks stay stricter.
def signatureBits : List Nat → Option UInt64
  | 45 :: digits => negativeBits digits
  | 43 :: digits => (parseDecimal digits).map Nat.toUInt64
  | digits => (parseDecimal digits).map Nat.toUInt64

theorem plusUsesUnsignedMagnitude (digits : List Nat) :
    signatureBits (43 :: digits) = (parseDecimal digits).map Nat.toUInt64 := by
  rfl

-- Signed bit patterns precede half-open dependency ranges in Character units.
-- @describe word ParserProofs.Runtime.KlibManifestFields.run
def run (input : Input) : Result := Id.run do
  let boundary := input.signatureLength.toNat
  let units := (input.characters.extract 0 boundary).toList.map UInt64.toNat
  let signatures := if input.hasSignatures then
      (splitSignatureTokens units).filterMap signatureBits
    else [1]
  let mut values := signatures.toArray
  let mut start := boundary
  for i in [boundary:input.characters.size] do
    if isSignatureSeparator input.characters[i]!.toNat then
      if start < i then
        values := (values.push (start - boundary).toUInt64).push (i - boundary).toUInt64
      start := i + 1
  if start < input.characters.size then
    values := (values.push (start - boundary).toUInt64).push (input.characters.size - boundary).toUInt64
  return ⟨signatures.length.toUInt64, values⟩

end ParserProofs.Runtime.KlibManifestFields

end
