import ParserProofs.RangeMemberToRuntime

namespace ParserProofs.Tests.RangeRuntimeDispatch

open ParserProofs.RangeRuntimeDispatch

theorem unsignedStepCallsUseSource (arity : Int) (nonZero : arity ≠ 0) :
    linkName .uintRange "step" arity = none ∧
    linkName .uintProgression "step" arity = none ∧
    linkName .ulongRange "step" arity = none ∧
    linkName .ulongProgression "step" arity = none := by
  simp [linkName, nonZero]

theorem ulongContainsAndSumUseSource (arity : Int) :
    linkName .ulongRange "contains" arity = none ∧
    linkName .ulongProgression "contains" arity = none ∧
    linkName .ulongRange "sum" arity = none ∧
    linkName .ulongProgression "sum" arity = none := by
  exact ⟨rfl, rfl, rfl, rfl⟩

example : linkName .charProgression "toList" 0 = some "__kk_char_range_toList" := by decide

example : linkName .charProgression "take" 1 = some "__kk_range_take" := by decide

example : linkName .longRange "firstOrNull" 0 = some "__kk_long_range_firstOrNull" := by decide

example : linkName .longRange "firstOrNull" 1 = some "__kk_range_firstOrNull_predicate" := by decide

example : linkName .uintRange "first" 1 = none := by decide

example : linkName .uintProgression "first" 1 = some "__kk_uint_range_first_predicate" := by decide

open ParserProofs.RangeMemberFallback in
theorem rangeRandomRequiresDeclarations :
    (eligibility .intRange "random" 0).resultFallback = false ∧
    (eligibility .longRange "randomOrNull" 1).resultFallback = false ∧
    (eligibility .ulongRange "random" 1).sourceLookup = true ∧
    (eligibility .charRange "randomOrNull" 0).sourceLookup = true ∧
    (eligibility .longRange "step" 1).resultFallback = true := by decide

end ParserProofs.Tests.RangeRuntimeDispatch
