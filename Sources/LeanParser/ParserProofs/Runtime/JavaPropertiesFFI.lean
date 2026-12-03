import ParserProofs.JavaProperties

set_option warningAsError true

namespace ParserProofs.Runtime.JavaPropertiesFFI

open ParserProofs.JavaProperties

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

/-- Input words are UTF-16 code units. Success output is `[0, pairCount]`
    followed by key length, key units, value length, and value units for each
    pair in occurrence order. A one-word `[1]` result is a malformed Unicode
    escape. -/
@[export kswiftk_lean_java_properties_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let words ← readValues context inputCount.toNat
  if words.any (· > 65535) then
    return failure
  let units := words.map UInt64.toNat
  match javaPropertiesParse units with
  | .ok properties =>
    writeAll context ((javaPropertiesEncodePairs properties).map UInt64.ofNat)
  | .error .malformedUnicodeEscape =>
    writeAll context [1]

end ParserProofs.Runtime.JavaPropertiesFFI
