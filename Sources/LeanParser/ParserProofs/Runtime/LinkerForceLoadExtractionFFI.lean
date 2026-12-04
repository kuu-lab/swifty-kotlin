import ParserProofs.LinkerForceLoadExtraction

set_option warningAsError true

namespace ParserProofs.Runtime.LinkerForceLoadExtractionFFI

open ParserProofs.LinkerForceLoadExtraction

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def encodeStrings (values : List FLBytes) : List UInt64 :=
  [UInt64.ofNat values.length] ++ values.flatMap fun bytes =>
    UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

/-- Input words are `[argumentCount, byteCount, byte..., ...]`. Output is
    `[valid] ++ encoded force-loaded paths ++ encoded retained arguments`. -/
@[export kswiftk_lean_linker_force_load_extraction_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat < 1 then
    throw (IO.userError "force_load extraction expects an argument count")
  let count := (readInput context 0).toNat
  let mut index := 1
  let mut reversed : List FLBytes := []
  for _ in [:count] do
    if index >= inputCount.toNat then
      throw (IO.userError "force_load extraction input ended before a byte count")
    let length := (readInput context (UInt64.ofNat index)).toNat
    index := index + 1
    if length > inputCount.toNat - index then
      throw (IO.userError "force_load extraction input ended inside an argument")
    let mut bytes : List UInt8 := []
    for _ in [:length] do
      let word := readInput context (UInt64.ofNat index)
      if word > 255 then
        throw (IO.userError "force_load extraction input is not a byte sequence")
      bytes := word.toUInt8 :: bytes
      index := index + 1
    reversed := bytes.reverse :: reversed
  if index != inputCount.toNat then
    throw (IO.userError "force_load extraction input has trailing words")
  let args := reversed.reverse
  let paths? := flPaths? args
  let valid : UInt64 := if paths?.isSome then 1 else 0
  writeAll context ([valid] ++ encodeStrings (paths?.getD []) ++ encodeStrings (flKept args))

end ParserProofs.Runtime.LinkerForceLoadExtractionFFI
