import ParserProofs.InlineAccessorBodyBoundary

namespace ParserProofs.Runtime.InlineAccessorBodyBoundary

structure Input where
  tokens : Array UInt64

structure Result where
  position : UInt64

def run (input : Input) : Result :=
  ⟨UInt64.ofNat (ParserProofs.InlineAccessorBodyBoundary.find (input.tokens.toList.map UInt64.toNat))⟩

end ParserProofs.Runtime.InlineAccessorBodyBoundary
