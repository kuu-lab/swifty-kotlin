import ParserProofs.RangeMemberToRuntime

namespace ParserProofs.Runtime.RangeMemberFallback

open ParserProofs.RangeMemberFallback

structure ScanInput where
  member : ByteArray
  receiver : Receiver
  arity : UInt64

structure ScanResult where
  typedFallback : Bool
  sourceLookup : Bool
  resultFallback : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let decision := eligibility input.receiver
    ((String.fromUTF8? input.member).getD "") input.arity.toNat
  ⟨decision.typedFallback, decision.sourceLookup, decision.resultFallback⟩

end ParserProofs.Runtime.RangeMemberFallback
