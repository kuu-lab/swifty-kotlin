import ParserProofs.StdlibSnapshotFingerprint

namespace ParserProofs.Runtime.StdlibSnapshotFingerprint

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  secondLane : UInt64

def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.StdlibSnapshotFingerprint.secondLane input.bytes⟩

end ParserProofs.Runtime.StdlibSnapshotFingerprint
