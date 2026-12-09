import ParserProofs.ArgumentMapping
import Std.Data.HashMap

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
