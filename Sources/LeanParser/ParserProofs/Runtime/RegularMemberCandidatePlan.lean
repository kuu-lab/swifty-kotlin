import ParserProofs.RegularMemberCandidatePlan

namespace ParserProofs.Runtime.RegularMemberCandidatePlan

open ParserProofs.RegularMemberCandidatePlan

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  candidateIndices : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨planWords input.words⟩

end ParserProofs.Runtime.RegularMemberCandidatePlan
