import ParserProofs.ErasedGenericReturnLambdaClaims

namespace ParserProofs.Runtime.ErasedGenericReturnLambdaClaims

structure Input where
  words : Array UInt64

structure Output where
  words : Array UInt64

-- @describe word
def run (input : Input) : Output :=
  { words := ParserProofs.ErasedGenericReturnLambdaClaims.collectEncoded input.words }

end ParserProofs.Runtime.ErasedGenericReturnLambdaClaims
