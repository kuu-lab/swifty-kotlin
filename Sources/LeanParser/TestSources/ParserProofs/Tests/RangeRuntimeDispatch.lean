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
theorem endAliasRequiresOrdinaryDeclaration :
    linkName .intRange "end" 0 = none ∧
    linkName .longRange "end" 0 = none ∧
    linkName .charProgression "end" 0 = none ∧
    linkName .uintRange "end" 0 = none ∧
    linkName .ulongRange "end" 0 = none ∧
    (eligibility .intRange "end" 0).resultFallback = false ∧
    (eligibility .longRange "end" 0).resultFallback = false ∧
    (eligibility .charRange "end" 0).resultFallback = false ∧
    (eligibility .uintRange "end" 0).resultFallback = false ∧
    (eligibility .ulongProgression "end" 0).resultFallback = false ∧
    (eligibility .intRange "start" 0).resultFallback = true ∧
    (eligibility .longRange "endInclusive" 0).resultFallback = true ∧
    (eligibility .charRange "endExclusive" 0).resultFallback = true := by decide

open ParserProofs.RangeMemberFallback in
theorem rangeRandomRequiresDeclarations :
    (eligibility .intRange "random" 0).resultFallback = false ∧
    (eligibility .longRange "randomOrNull" 1).resultFallback = false ∧
    (eligibility .ulongRange "random" 1).sourceLookup = true ∧
    (eligibility .charRange "randomOrNull" 0).sourceLookup = true ∧
    (eligibility .longRange "step" 1).resultFallback = true := by decide

open ParserProofs.RangeMemberFallback in
theorem projectionFallbackFollowsAnExistingRuntimeRoute :
    (eligibility .intRange "mapIndexed" 1).resultFallback = false ∧
    (eligibility .intProgression "mapNotNull" 1).resultFallback = false ∧
    (eligibility .uintRange "mapNotNull" 1).resultFallback = false ∧
    (eligibility .ulongProgression "mapIndexed" 1).resultFallback = false ∧
    (eligibility .longRange "mapIndexed" 1).resultFallback = true ∧
    (eligibility .charProgression "mapNotNull" 1).resultFallback = true ∧
    (eligibility .intRange "map" 1).resultFallback = true ∧
    (eligibility .intRange "mapIndexed" 1).sourceLookup = true := by decide

open ParserProofs.RangeMemberFallback in
theorem filterFallbackFollowsAnExistingRuntimeRoute :
    (eligibility .intRange "filter" 1).resultFallback = false ∧
    (eligibility .intProgression "filterIndexed" 1).resultFallback = false ∧
    (eligibility .uintRange "filterNot" 1).resultFallback = false ∧
    (eligibility .ulongProgression "filter" 1).resultFallback = false ∧
    (eligibility .longRange "filter" 1).resultFallback = true ∧
    (eligibility .charProgression "filterIndexed" 1).resultFallback = true ∧
    (eligibility .longProgression "filterNot" 1).resultFallback = true ∧
    (eligibility .intRange "filter" 1).sourceLookup = true := by decide

open ParserProofs.RangeMemberFallback in
theorem shortCircuitPredicateFallbackUsesExistingRuntimeRoutes :
    (eligibility .intRange "find" 1).resultFallback = false ∧
    (eligibility .intProgression "findLast" 1).resultFallback = false ∧
    (eligibility .uintRange "any" 1).resultFallback = false ∧
    (eligibility .ulongRange "all" 1).resultFallback = false ∧
    (eligibility .intRange "none" 1).resultFallback = false ∧
    (eligibility .longRange "find" 1).resultFallback = true ∧
    (eligibility .charProgression "all" 1).resultFallback = true ∧
    (eligibility .intRange "find" 1).sourceLookup = true ∧
    (eligibility .intRange "first" 1).resultFallback = false ∧
    (eligibility .intRange "last" 0).resultFallback = true := by decide

open ParserProofs.RangeMemberFallback in
theorem reductionFallbackUsesExistingRuntimeRoutes :
    (eligibility .intRange "reduce" 1).resultFallback = false ∧
    (eligibility .intProgression "reduceIndexed" 1).resultFallback = false ∧
    (eligibility .uintRange "foldIndexed" 2).resultFallback = false ∧
    (eligibility .ulongRange "reduceIndexed" 1).resultFallback = false ∧
    (eligibility .longRange "reduce" 1).resultFallback = true ∧
    (eligibility .charRange "reduceIndexed" 1).resultFallback = true ∧
    (eligibility .longRange "foldIndexed" 2).resultFallback = true ∧
    (eligibility .intRange "fold" 2).resultFallback = true ∧
    (eligibility .intRange "reduce" 1).sourceLookup = true := by decide

open ParserProofs.RangeMemberFallback in
theorem segmentationFallbackUsesExistingRuntimeRoutes :
    (eligibility .intRange "take" 1).resultFallback = false ∧
    (eligibility .intProgression "drop" 1).resultFallback = false ∧
    (eligibility .uintRange "chunked" 1).resultFallback = false ∧
    (eligibility .ulongRange "windowed" 3).resultFallback = false ∧
    (eligibility .longProgression "take" 1).resultFallback = true ∧
    (eligibility .charRange "drop" 1).resultFallback = true ∧
    (eligibility .longRange "windowed" 3).resultFallback = true ∧
    (eligibility .longRange "windowed" 4).resultFallback = false ∧
    (eligibility .intRange "windowed" 1).sourceLookup = true := by decide

open ParserProofs.RangeMemberFallback in
theorem scalarFallbackUsesExistingRuntimeRoutes :
    (eligibility .intRange "sorted" 0).resultFallback = false ∧
    (eligibility .uintRange "count" 0).resultFallback = false ∧
    (eligibility .ulongRange "sum" 0).resultFallback = false ∧
    (eligibility .intProgression "firstOrNull" 0).resultFallback = false ∧
    (eligibility .longRange "firstOrNull" 0).resultFallback = true ∧
    (eligibility .charRange "sorted" 0).resultFallback = true ∧
    (eligibility .intRange "firstOrNull" 1).resultFallback = false ∧
    (eligibility .intRange "toList" 0).resultFallback = true ∧
    (eligibility .intProgression "firstOrNull" 0).sourceLookup = true := by decide

open ParserProofs.RangeMemberFallback in
theorem rangeToListPreservesDirectBootstrapAndSourceEligibility :
    linkName .intRange "toList" 0 = some "__kk_range_toList" ∧
    (eligibility .intProgression "toList" 0).resultFallback = true ∧
    (eligibility .ulongRange "toList" 0).resultFallback = false ∧
    (eligibility .uintProgression "toList" 0).sourceLookup = true := by decide

open ParserProofs.RangeMemberFallback in
theorem predicateExtremumFallbackUsesExistingRuntimeRoutes :
    (eligibility .intRange "first" 1).resultFallback = false ∧
    (eligibility .uintRange "last" 1).resultFallback = false ∧
    (eligibility .ulongProgression "firstOrNull" 1).resultFallback = false ∧
    (eligibility .ulongProgression "last" 1).resultFallback = false ∧
    (eligibility .longRange "first" 1).resultFallback = true ∧
    (eligibility .charProgression "lastOrNull" 1).resultFallback = true ∧
    (eligibility .ulongProgression "last" 0).resultFallback = true ∧
    (eligibility .intRange "lastOrNull" 1).sourceLookup = true := by decide

open ParserProofs.RangeMemberFallback in
theorem rangeForEachRetainsExistingDirectRoutes :
    linkName .intRange "forEach" 1 = some "__kk_range_forEach" ∧
    (eligibility .intProgression "forEach" 1).resultFallback = true ∧
    (eligibility .longProgression "forEach" 1).resultFallback = true ∧
    (eligibility .charRange "forEach" 1).resultFallback = true ∧
    (eligibility .uintRange "forEach" 1).resultFallback = false ∧
    (eligibility .ulongRange "forEach" 1).resultFallback = false ∧
    (eligibility .uintRange "forEach" 1).sourceLookup = true ∧
    (eligibility .longRange "forEach" 1).sourceLookup = true := by decide

open ParserProofs.RangeMemberFallback in
theorem rangeMapKeepsWiredBootstrapAndOrdinarySourceLookup :
    linkName .intRange "map" 1 = some "__kk_range_map" ∧
    (eligibility .intProgression "map" 1).resultFallback = true ∧
    (eligibility .longRange "map" 1).resultFallback = true ∧
    (eligibility .charProgression "map" 1).resultFallback = true ∧
    (eligibility .uintRange "map" 1).resultFallback = false ∧
    (eligibility .ulongProgression "map" 1).resultFallback = false ∧
    (eligibility .uintRange "map" 1).sourceLookup = true ∧
    (eligibility .ulongProgression "map" 1).sourceLookup = true := by decide

end ParserProofs.Tests.RangeRuntimeDispatch
