import ParserProofs.SequenceBuilderCallRewritePlan

namespace ParserProofs.Runtime.SequenceBuilderCallRewritePlan

structure Input where
  callKind : UInt64
  argumentCount : UInt64
  fqNameCount : UInt64
  fqName0 : UInt64
  fqName1 : UInt64
  fqName2 : UInt64
  fqName3 : UInt64
  expectedFQName0 : UInt64
  expectedFQName1 : UInt64
  expectedFQName2 : UInt64
  expectedFQName3 : UInt64
  isSuspend : Bool
  canBoxYieldValue : Bool

structure Verdict where
  action : UInt64
  boxYieldValue : Bool
  canThrow : Bool

-- @describe word
def run (input : Input) : Verdict :=
  let plan := ParserProofs.sequenceBuilderCallPlan {
    callKind := input.callKind.toNat
    argumentCount := input.argumentCount.toNat
    fqNameCount := input.fqNameCount.toNat
    fqName0 := input.fqName0.toNat
    fqName1 := input.fqName1.toNat
    fqName2 := input.fqName2.toNat
    fqName3 := input.fqName3.toNat
    expectedFQName0 := input.expectedFQName0.toNat
    expectedFQName1 := input.expectedFQName1.toNat
    expectedFQName2 := input.expectedFQName2.toNat
    expectedFQName3 := input.expectedFQName3.toNat
    isSuspend := input.isSuspend
    canBoxYieldValue := input.canBoxYieldValue
  }
  ⟨UInt64.ofNat plan.action, plan.boxYieldValue, plan.canThrow⟩

end ParserProofs.Runtime.SequenceBuilderCallRewritePlan
