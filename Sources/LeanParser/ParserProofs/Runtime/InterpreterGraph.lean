import ParserProofs.InterpreterGraph

namespace ParserProofs.Runtime.InterpreterGraph

open ParserProofs.InterpreterGraph

structure ScanInput where
  bytes : ByteArray
  functionCount : UInt64
  entryIndex : UInt64

structure ScanResult where
  words : Array UInt64

def run (input : ScanInput) : ScanResult :=
  let funcs := parseFuncs input.bytes.toList input.functionCount.toNat
  let result := analyze funcs input.entryIndex.toNat
  let encoded := encodeResult result
  ⟨(encoded.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.InterpreterGraph
