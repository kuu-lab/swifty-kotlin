import ParserProofs.InferredPropertyPrecheckToPublication

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe scalar ParserProofs.Runtime.InferredPropertyPrecheck.run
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
end

section
namespace ParserProofs.Runtime.InferredPropertyPublication

open ParserProofs.InferredPropertyPublication

structure Input where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasDelegate : Bool
  hasInitializer : Bool
  isVar : Bool
  hasContextReceivers : Bool
  hasTypeParameters : Bool
  getterHasReturnType : Bool
  getterBody : AccessorBody
  hasSetter : Bool
  setterHasBody : Bool

structure Result where
  publication : Publication

-- @describe scalar ParserProofs.Runtime.InferredPropertyPublication.run
def run (input : Input) : Result :=
  ⟨select {
    hasDeclaredType := input.hasDeclaredType
    hasBackingField := input.hasBackingField
    hasReceiver := input.hasReceiver
    hasDelegate := input.hasDelegate
    hasInitializer := input.hasInitializer
    isVar := input.isVar
    hasContextReceivers := input.hasContextReceivers
    hasTypeParameters := input.hasTypeParameters
    getterHasReturnType := input.getterHasReturnType
    getterBody := input.getterBody
    hasSetter := input.hasSetter
    setterHasBody := input.setterHasBody
  }⟩

end ParserProofs.Runtime.InferredPropertyPublication
end
