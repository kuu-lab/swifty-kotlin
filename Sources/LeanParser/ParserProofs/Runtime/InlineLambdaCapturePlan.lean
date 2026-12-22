import ParserProofs.InlineLambdaLowering

namespace ParserProofs.Runtime.InlineLambdaCapturePlan

open ParserProofs

-- @describe word
def run (input : InlineLambdaCapturePlanInput) : InlineLambdaCapturePlanResult :=
  inlineLambdaCapturePlan input

end ParserProofs.Runtime.InlineLambdaCapturePlan
