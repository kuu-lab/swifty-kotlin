import ParserProofs.FoldAccumulator

namespace ParserProofs.Runtime.FoldAccumulator

structure ScanInput where
  kinds : ByteArray
  expectedStart : UInt64
  expectedHasTypeParameter : Bool

structure ScanResult where
  retryWithExpected : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.FoldAccumulator.shouldRetryWithExpected input.kinds.data
    input.expectedStart.toNat input.expectedHasTypeParameter⟩

end ParserProofs.Runtime.FoldAccumulator
