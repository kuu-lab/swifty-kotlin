import ParserProofs.KlibCompatibility

set_option warningAsError true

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
