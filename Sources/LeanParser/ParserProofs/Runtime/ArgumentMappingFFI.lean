import ParserProofs.ArgumentMapping

/-!
FFI wrapper for the argument mapping scan.

Input words:
  [paramCount, argCount,
   vararg flags (P), hasDefault flags (P), callableType flags (P),
   per argument 3 words: flags, valueParamRes, ctxParamRes]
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

@[export kswiftk_lean_argument_mapping_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let p := (readWord context 0).toNat
  let a := (readWord context 1).toNat
  if inputCount < UInt64.ofNat (2 + 3 * p + 3 * a) then
    return failure
  let vararg ← bools context 2 p
  let hasDefault ← bools context (2 + p) p
  let callableType ← bools context (2 + 2 * p) p
  let params : AMParams := { vararg, hasDefault, callableType }
  let mut args : List AMArg := []
  for i in [0:a] do
    let base := 2 + 3 * p + 3 * i
    let flags := (readWord context (UInt64.ofNat base)).toNat
    let vres := (readWord context (UInt64.ofNat (base + 1))).toNat
    let cres := (readWord context (UInt64.ofNat (base + 2))).toNat
    args := {
      labelPresent := flags % 2 == 1
      valueParamRes := vres
      ctxParamRes := cres
      spread := (flags / 2) % 2 == 1
      trailingExplicit := (flags / 4) % 2 == 1
      trailingMarker := (flags / 8) % 2 == 1
      bindsToLast := (flags / 16) % 2 == 1
      callable := (flags / 32) % 2 == 1
    } :: args
  let argList := args.reverse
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
        writeWord context (UInt64.ofNat ctxMap.length)
        for (ai, pi) in ctxMap do
          writeWord context (UInt64.ofNat ai)
          writeWord context (UInt64.ofNat pi)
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
