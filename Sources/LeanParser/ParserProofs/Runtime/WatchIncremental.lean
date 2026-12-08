import ParserProofs.WatchIncremental

namespace ParserProofs.Runtime.WatchIncremental

structure ScanInput where
  bytes : ByteArray
  isJVM : Bool

structure ScanResult where
  valid : Bool
  shouldAppend : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match CLIArguments.parseInput input.bytes.toList with
  | none => ⟨false, false⟩
  | some args => ⟨true, ParserProofs.WatchIncremental.shouldAppend input.isJVM args⟩

end ParserProofs.Runtime.WatchIncremental
