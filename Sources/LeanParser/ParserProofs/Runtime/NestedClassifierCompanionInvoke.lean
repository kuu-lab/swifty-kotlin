import ParserProofs.NestedClassifierCompanionInvoke

namespace ParserProofs.Runtime.NestedClassifierCompanionInvoke

open ParserProofs.NestedClassifierCompanionInvoke

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨planWords input.words⟩

end ParserProofs.Runtime.NestedClassifierCompanionInvoke
