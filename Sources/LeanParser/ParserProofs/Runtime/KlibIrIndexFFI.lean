import ParserProofs.KlibIrIndex

namespace ParserProofs.Runtime.KlibIrIndexFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/-- Input words are the chunk size, header size (max word for an incomplete header),
    and the sizes as signed 64-bit words. The result begins with a status word. -/
@[export kswiftk_lean_klib_ir_index_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let missingHeader : UInt64 := 18446744073709551615
  if inputCount < 2 then return missingHeader
  let chunkSize := readInput context 0
  let headerSize := readInput context 1
  let mut sizes := []
  for index in [2:inputCount.toNat] do
    sizes := (readInput context index.toUInt64).toInt64.toInt :: sizes
  let header := if headerSize == missingHeader then none else some headerSize.toNat
  match KlibIrIndex.offsets chunkSize.toNat header sizes.reverse with
  | .ok offsets =>
    writeOutput context 0 0
    let mut written : UInt64 := 1
    for offset in offsets do
      writeOutput context written offset.toUInt64
      written := written + 1
    return written
  | .error (.invalidSize size) =>
    writeOutput context 0 1
    writeOutput context 1 size.toInt64.toUInt64
    return 2
  | .error .incompleteSizeHeader =>
    writeOutput context 0 2
    return 1
  | .error .truncatedPayload =>
    writeOutput context 0 3
    return 1

end ParserProofs.Runtime.KlibIrIndexFFI
