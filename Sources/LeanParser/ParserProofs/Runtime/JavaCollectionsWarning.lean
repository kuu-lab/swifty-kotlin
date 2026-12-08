import ParserProofs.JavaCollectionsPlatform

namespace ParserProofs.Runtime.JavaCollectionsWarning

structure ScanInput where
  arguments : ByteArray
  explicitCount : UInt64
  expectedCount : UInt64

structure ScanResult where
  shouldWarn : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.JavaCollectionsPlatform.shouldWarn
    input.arguments.toList input.explicitCount.toNat input.expectedCount.toNat⟩

end ParserProofs.Runtime.JavaCollectionsWarning
