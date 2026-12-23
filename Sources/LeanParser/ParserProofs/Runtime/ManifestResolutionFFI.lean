import ParserProofs.AndroidManifestPlans

namespace ParserProofs.Runtime.ManifestResolutionFFI

open ParserProofs.ManifestResolution

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readWord (context : USize) (limit index : Nat) : IO UInt64 := do
  if index >= limit then
    throw (IO.userError "Incomplete manifest resolution input")
  return readInput context index.toUInt64

private def readString (context : USize) (limit start : Nat) : IO (String × Nat) := do
  let length := (← readWord context limit start).toNat
  let endIndex := start + 1 + length
  if endIndex > limit then
    throw (IO.userError "Incomplete manifest resolution string")
  let mut bytes := ByteArray.empty
  for index in [start + 1:endIndex] do
    let word := readInput context index.toUInt64
    if word > 255 then
      throw (IO.userError "Invalid manifest resolution byte")
    bytes := bytes.push word.toUInt8
  let some value := String.fromUTF8? bytes
    | throw (IO.userError "Invalid manifest resolution UTF-8")
  return (value, endIndex)

private def readSubstitution (context : USize) (limit start : Nat) (applicationID : String) :
    IO (String × Nat) := do
  let count := (← readWord context limit start).toNat
  if count == 0 || count > limit - (start + 1) then
    throw (IO.userError "Invalid manifest resolution piece count")
  let mut pieces := []
  let mut index := start + 1
  for _ in [:count] do
    let (piece, next) ← readString context limit index
    pieces := piece :: pieces
    index := next
  return (substituteApplicationID applicationID pieces.reverse, index)

private def readQualification (context : USize) (limit start : Nat) (packageName : String) :
    IO (String × Nat) := do
  let (element, attributeIndex) ← readString context limit start
  let (attributeName, valueIndex) ← readString context limit attributeIndex
  let (value, flagsIndex) ← readString context limit valueIndex
  let leadingDot ← readWord context limit flagsIndex
  let anyDot ← readWord context limit (flagsIndex + 1)
  if leadingDot > 1 || anyDot > 1 then
    throw (IO.userError "Invalid manifest resolution dot flags")
  return (qualify packageName element attributeName value (leadingDot == 1) (anyDot == 1), flagsIndex + 2)

/- Inputs start with [operation, rowCount, commonString]. Strings are byte count
   followed by UTF-8 bytes, one per word. Operation 0 uses the application ID
   and rows of [pieceCount, pieces...]. Operation 1 uses the package name and
   rows of [element, attributeName, value, leadingDot, anyDot]. Each row returns one
   length-prefixed UTF-8 string. -/
@[export kswiftk_lean_manifest_resolution_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let limit := inputCount.toNat
  let operation ← readWord context limit 0
  let count := (← readWord context limit 1).toNat
  let (commonString, start) ← readString context limit 2
  if operation > 1 || count > limit - start then
    throw (IO.userError "Invalid manifest resolution header")
  let readRow := if operation == 0 then readSubstitution else readQualification
  let mut inputIndex := start
  let mut outputIndex := 0
  for _ in [:count] do
    let (value, next) ← readRow context limit inputIndex commonString
    inputIndex := next
    let bytes := value.toUTF8
    writeOutput context outputIndex.toUInt64 bytes.size.toUInt64
    outputIndex := outputIndex + 1
    for byte in bytes do
      writeOutput context outputIndex.toUInt64 (UInt64.ofNat byte.toNat)
      outputIndex := outputIndex + 1
  if inputIndex != limit then
    throw (IO.userError "Trailing manifest resolution input")
  return outputIndex.toUInt64

end ParserProofs.Runtime.ManifestResolutionFFI
