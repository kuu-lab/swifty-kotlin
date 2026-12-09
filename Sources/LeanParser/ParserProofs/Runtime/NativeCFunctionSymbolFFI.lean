import ParserProofs.NativeCFunctionSymbol

set_option warningAsError true

namespace ParserProofs.Runtime.NativeCFunctionSymbolFFI

open ParserProofs.NativeCFunctionSymbol

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readSegment (context : USize) (size start : Nat) (decode : UInt64 → α) :
    IO (List α × Nat) := do
  if start >= size then
    throw (IO.userError "Missing native C symbol segment length")
  let count := (readInput context (UInt64.ofNat start)).toNat
  let first := start + 1
  if count > size - first then
    throw (IO.userError "Truncated native C symbol segment")
  let mut reversed := []
  for i in [:count] do
    reversed := decode (readInput context (UInt64.ofNat (first + i))) :: reversed
  return (reversed.reverse, first + count)

private def readByteSegments (context : USize) (size start : Nat) : IO (List (List UInt8)) := do
  let mut index := start
  let mut reversed := []
  while index < size do
    let (bytes, next) ← readSegment context size index UInt64.toUInt8
    reversed := bytes :: reversed
    index := next
  return reversed.reverse

private def decodeScalar (word : UInt64) : NameScalar :=
  ⟨Char.ofNat word.toUInt32.toNat, word.toNat.testBit 32, word.toNat.testBit 33⟩

private def writeBytes (context : USize) (bytes : List UInt8) : IO UInt64 := do
  for (byte, i) in bytes.zipIdx do
    writeOutput context (UInt64.ofNat i) byte.toUInt64
  return UInt64.ofNat bytes.length

@[export kswiftk_lean_native_jvm_name_compute]
def computeJvmName (context : USize) (size : UInt64) : IO UInt64 := do
  let arguments ← readByteSegments context size.toNat 0
  writeBytes context ((selectJvmName arguments).getD [])

@[export kswiftk_lean_native_c_function_symbol_compute]
def computeFunctionSymbol (context : USize) (size : UInt64) : IO UInt64 := do
  if size == 0 then
    throw (IO.userError "Missing native C symbol ID")
  let id := (readInput context 0).toUInt32.toInt32
  let (declaredName, jvmStart) ← readSegment context size.toNat 1 decodeScalar
  let (jvmName, facadeStart) ← readSegment context size.toNat jvmStart decodeScalar
  let (facade, namespaceStart) ← readSegment context size.toNat facadeStart decodeScalar
  let namespaceComponents ← readByteSegments context size.toNat namespaceStart
  let symbol := cFunctionSymbol id declaredName jvmName facade namespaceComponents
  writeBytes context symbol.toUTF8.toList

end ParserProofs.Runtime.NativeCFunctionSymbolFFI
