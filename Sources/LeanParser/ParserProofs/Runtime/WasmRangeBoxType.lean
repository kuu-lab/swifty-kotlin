import ParserProofs.WasmRuntimeShimPlanning

namespace ParserProofs.Runtime.WasmRangeBoxType

structure ScanInput where
  helper : ByteArray

structure ScanResult where
  bytes : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let helper := (String.fromUTF8? input.helper).getD ""
  let name := ParserProofs.WasmRangeBoxType.classify helper
  ⟨name.toUTF8.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.WasmRangeBoxType
