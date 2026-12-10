import ParserProofs.DefaultMaskLayout

namespace ParserProofs.JVMDefaultCallableShape

def parameterStart (parameterCount defaultParameterCount : Nat)
    (hasDispatch hasExtension isSuspend : Bool) : Option Nat :=
  let dispatch := hasDispatch.toNat
  let maskWords := maskWordCount (parameterCount - hasExtension.toNat)
  let expectedCount := dispatch + parameterCount + isSuspend.toNat + maskWords + 1
  if defaultParameterCount = expectedCount then some dispatch else none

theorem matched_parameter_range (parameterCount defaultParameterCount start : Nat)
    (hasDispatch hasExtension isSuspend : Bool)
    (h : parameterStart parameterCount defaultParameterCount hasDispatch hasExtension isSuspend = some start) :
    start + parameterCount < defaultParameterCount := by
  simp only [parameterStart] at h
  split at h
  · simp_all
    omega
  · simp at h

end ParserProofs.JVMDefaultCallableShape
