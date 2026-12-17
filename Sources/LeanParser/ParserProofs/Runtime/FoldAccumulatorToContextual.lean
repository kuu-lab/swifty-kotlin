import ParserProofs.FoldAccumulator

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.FoldAccumulator

structure ScanInput where
  kinds : ByteArray
  expectedStart : UInt64
  expectedHasTypeParameter : Bool

structure ScanResult where
  retryWithExpected : Bool

-- @describe word ParserProofs.Runtime.FoldAccumulator.run
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.FoldAccumulator.shouldRetryWithExpected input.kinds.data
    input.expectedStart.toNat input.expectedHasTypeParameter⟩

end ParserProofs.Runtime.FoldAccumulator
end

section
namespace ParserProofs.Runtime.FoldContextualInitial

structure Input where
  hasError : Bool
  isSubtype : Bool

structure Result where
  acceptContextual : Bool

-- @describe word ParserProofs.Runtime.FoldContextualInitial.run
def run (input : Input) : Result :=
  ⟨ParserProofs.FoldAccumulator.acceptContextualInitial input.hasError input.isSubtype⟩

end ParserProofs.Runtime.FoldContextualInitial
end
