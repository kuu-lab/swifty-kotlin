import ParserProofs.LinuxMappedPaths

namespace ParserProofs.Runtime.LinuxMappedPaths

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let ranges := ParserProofs.LinuxMappedPaths.pathRanges input.bytes
  ⟨ranges.foldl (fun words (start, stop) =>
    (words.push (UInt64.ofNat start)).push (UInt64.ofNat stop)) #[]⟩

end ParserProofs.Runtime.LinuxMappedPaths
