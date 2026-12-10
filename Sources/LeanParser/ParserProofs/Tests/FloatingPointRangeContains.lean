import ParserProofs.FloatingPointRangeContains

namespace ParserProofs.Tests.FloatingPointRangeContains

open ParserProofs.FloatingPointRangeContains

example : plan ⟨true, 10, 10, 10, 11, 0⟩ = .floatDirect := by native_decide
example : plan ⟨true, 10, 11, 10, 11, 17⟩ = .promoteFloatBoundsInclusive := by native_decide
example : plan ⟨true, 10, 11, 10, 11, 18⟩ = .promoteFloatBoundsExclusive := by native_decide
example : plan ⟨true, 10, 11, 10, 11, 0⟩ = .truncateValueToFloat := by native_decide
example : plan ⟨true, 10, 11, 10, 11, 19⟩ = .truncateValueToFloat := by native_decide
example : plan ⟨true, 11, 10, 10, 11, 0⟩ = .doubleDirect := by native_decide
example : plan ⟨true, 11, 11, 10, 11, 18⟩ = .doubleDirect := by native_decide
example : plan ⟨true, 12, 10, 10, 11, 0⟩ = .none := by native_decide
example : plan ⟨true, 10, 12, 10, 11, 0⟩ = .none := by native_decide
example : plan ⟨false, 10, 10, 10, 11, 0⟩ = .none := by native_decide
example : decodePlan (encodePlan .promoteFloatBoundsExclusive) = some .promoteFloatBoundsExclusive := by native_decide

end ParserProofs.Tests.FloatingPointRangeContains
