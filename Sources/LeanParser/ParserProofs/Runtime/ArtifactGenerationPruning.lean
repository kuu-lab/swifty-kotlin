import ParserProofs.ArtifactGenerationPruning

namespace ParserProofs.Runtime.ArtifactGenerationPruning

structure ScanInput where
  modificationTimeBits : Array UInt64
  currentIndex : UInt64
  maxGenerations : UInt64
  nowBits : UInt64
  minimumAgeBits : UInt64

structure ScanResult where
  indices : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let indices := ParserProofs.ArtifactGenerationPruning.deletionIndices
    (input.modificationTimeBits.toList.map Float.ofBits) input.currentIndex.toNat
    input.maxGenerations.toNat (Float.ofBits input.nowBits) (Float.ofBits input.minimumAgeBits)
  ⟨(indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.ArtifactGenerationPruning
