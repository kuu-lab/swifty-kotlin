import ParserProofs.JVMMethodParameters

namespace ParserProofs.Runtime.JVMMethodParameterEncoding

open ParserProofs.JVMMethodParameters

structure ScanInput where
  pairs : Array UInt64

structure ScanResult where
  bytes : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let parameters := input.pairs.toList.map fun word =>
    { nameIndex := (word >>> 16).toUInt16, accessFlags := word.toUInt16 }
  let bytes := (encode parameters).getD []
  ⟨(bytes.map UInt8.toUInt64).toArray⟩

end ParserProofs.Runtime.JVMMethodParameterEncoding
