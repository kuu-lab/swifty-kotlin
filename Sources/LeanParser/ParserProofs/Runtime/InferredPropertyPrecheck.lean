import ParserProofs.InferredPropertyPrecheckToPublication

namespace ParserProofs.Runtime.InferredPropertyPrecheck

open ParserProofs.InferredPropertyPrecheck

structure Input where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasResolvedReceiver : Bool
  isVar : Bool
  hasTypeParameters : Bool
  hasContextReceivers : Bool
  getter : GetterShape
  getterHasReturnType : Bool
  setter : SetterShape
  hasInitializer : Bool
  hasDelegate : Bool
  isLazyDelegate : Bool
  hasDelegateParameters : Bool
  hasDelegateExpressionBody : Bool

structure Result where
  probe : Probe

-- @describe scalar
def run (input : Input) : Result :=
  ⟨select {
    hasDeclaredType := input.hasDeclaredType
    hasBackingField := input.hasBackingField
    hasReceiver := input.hasReceiver
    hasResolvedReceiver := input.hasResolvedReceiver
    isVar := input.isVar
    hasTypeParameters := input.hasTypeParameters
    hasContextReceivers := input.hasContextReceivers
    getter := input.getter
    getterHasReturnType := input.getterHasReturnType
    setter := input.setter
    hasInitializer := input.hasInitializer
    hasDelegate := input.hasDelegate
    isLazyDelegate := input.isLazyDelegate
    hasDelegateParameters := input.hasDelegateParameters
    hasDelegateExpressionBody := input.hasDelegateExpressionBody
  }⟩

end ParserProofs.Runtime.InferredPropertyPrecheck
