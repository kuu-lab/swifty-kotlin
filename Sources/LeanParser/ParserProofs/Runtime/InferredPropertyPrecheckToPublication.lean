import ParserProofs.InferredPropertyPrecheckToPublication

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.InferredPropertyPrecheck

open ParserProofs.InferredPropertyPrecheck

structure Input where
  hasDeclaredType : UInt8
  hasBackingField : UInt8
  hasReceiver : UInt8
  hasResolvedReceiver : UInt8
  isVar : UInt8
  hasTypeParameters : UInt8
  hasContextReceivers : UInt8
  getter : UInt8
  getterHasReturnType : UInt8
  setter : UInt8
  hasInitializer : UInt8
  hasDelegate : UInt8
  isLazyDelegate : UInt8
  hasDelegateParameters : UInt8
  hasDelegateExpressionBody : UInt8

structure Result where
  probe : UInt8

private def decodeGetter : UInt8 → GetterShape
  | 0 => .absent
  | 1 => .expression
  | _ => .other

private def decodeSetter : UInt8 → SetterShape
  | 0 => .absent
  | 1 => .unit
  | _ => .body

-- @describe scalar ParserProofs.Runtime.InferredPropertyPrecheck.run
def run (input : Input) : Result :=
  match select {
    hasDeclaredType := input.hasDeclaredType != 0
    hasBackingField := input.hasBackingField != 0
    hasReceiver := input.hasReceiver != 0
    hasResolvedReceiver := input.hasResolvedReceiver != 0
    isVar := input.isVar != 0
    hasTypeParameters := input.hasTypeParameters != 0
    hasContextReceivers := input.hasContextReceivers != 0
    getter := decodeGetter input.getter
    getterHasReturnType := input.getterHasReturnType != 0
    setter := decodeSetter input.setter
    hasInitializer := input.hasInitializer != 0
    hasDelegate := input.hasDelegate != 0
    isLazyDelegate := input.isLazyDelegate != 0
    hasDelegateParameters := input.hasDelegateParameters != 0
    hasDelegateExpressionBody := input.hasDelegateExpressionBody != 0
  } with
  | .skip => ⟨0⟩
  | .getter => ⟨1⟩
  | .extensionGetter => ⟨2⟩
  | .initializer => ⟨3⟩
  | .lazyBody => ⟨4⟩

end ParserProofs.Runtime.InferredPropertyPrecheck
end

section
namespace ParserProofs.Runtime.InferredPropertyPublication

open ParserProofs.InferredPropertyPublication

structure Input where
  hasDeclaredType : UInt8
  hasBackingField : UInt8
  hasReceiver : UInt8
  hasDelegate : UInt8
  hasInitializer : UInt8
  isVar : UInt8
  hasContextReceivers : UInt8
  hasTypeParameters : UInt8
  getterHasReturnType : UInt8
  getterBody : UInt8
  hasSetter : UInt8
  setterHasBody : UInt8

structure Result where
  tag : UInt8

private def decodeAccessorBody : UInt8 → AccessorBody
  | 1 => .block
  | 2 => .expression
  | _ => .absentOrUnit

-- @describe scalar ParserProofs.Runtime.InferredPropertyPublication.run
def run (input : Input) : Result :=
  match select {
    hasDeclaredType := input.hasDeclaredType != 0
    hasBackingField := input.hasBackingField != 0
    hasReceiver := input.hasReceiver != 0
    hasDelegate := input.hasDelegate != 0
    hasInitializer := input.hasInitializer != 0
    isVar := input.isVar != 0
    hasContextReceivers := input.hasContextReceivers != 0
    hasTypeParameters := input.hasTypeParameters != 0
    getterHasReturnType := input.getterHasReturnType != 0
    getterBody := decodeAccessorBody input.getterBody
    hasSetter := input.hasSetter != 0
    setterHasBody := input.setterHasBody != 0
  } with
  | .ineligible => ⟨0⟩
  | .getter => ⟨1⟩
  | .initializer => ⟨2⟩

end ParserProofs.Runtime.InferredPropertyPublication
end
