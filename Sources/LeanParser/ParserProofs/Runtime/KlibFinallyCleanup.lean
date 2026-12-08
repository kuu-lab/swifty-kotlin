import ParserProofs.KlibFinallyPlan

namespace ParserProofs.Runtime.KlibFinallyCleanup

structure Input where
  handlerDepths : Array UInt64
  destinationDepth : Nat

structure Result where
  steps : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let plan := KlibFinallyPlan.plan (input.handlerDepths.toList.map UInt64.toNat) input.destinationDepth
  ⟨(plan.flatMap fun step =>
    [UInt64.ofNat step.stackIndex, UInt64.ofNat step.skipping,
      (step.outerHandlerIndex.map UInt64.ofNat).getD (UInt64.ofNat (UInt64.size - 1))]).toArray⟩

end ParserProofs.Runtime.KlibFinallyCleanup
