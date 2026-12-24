import ParserProofs.ArtifactCacheLifecyclePlans

namespace ParserProofs.Runtime.StdlibSnapshotFingerprint

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  secondLane : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.StdlibSnapshotFingerprint.secondLane input.bytes⟩

end ParserProofs.Runtime.StdlibSnapshotFingerprint
