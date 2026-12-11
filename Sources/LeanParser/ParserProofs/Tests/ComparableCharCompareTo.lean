import ParserProofs.ComparableCharCompareTo

set_option warningAsError true

namespace ParserProofs.Tests.ComparableCharCompareTo

open ParserProofs.ComparableCharCompareTo

private def cleanFacts (safeCall receiverNullable : Bool) : Facts := {
  singleArgument := true
  compareToName := true
  knownComparableCallee := true
  receiverShape := .directName
  receiverNonEscaping := true
  safeCall := safeCall
  receiverNullable := receiverNullable
}

example : route (cleanFacts false false) = .directPrimitiveCompare := by decide
example : route (cleanFacts true false) = .nullMergedPrimitiveCompare := by decide
example : unwrapReceiver (cleanFacts true true) = true := by decide
example : unwrapReceiver (cleanFacts true false) = false := by decide
example : usesNullableResult (cleanFacts true true) = true := by decide
example : defersArgumentEvaluation (cleanFacts true true) = true := by decide
example : usesNullableResult (cleanFacts false false) = false := by decide
example : defersArgumentEvaluation (cleanFacts false false) = false := by decide

example : route { cleanFacts false false with compareToName := false } = .fallback := by decide
example : route { cleanFacts false false with knownComparableCallee := false } = .fallback := by decide
example : route { cleanFacts false false with receiverShape := .other } = .fallback := by decide
example : route { cleanFacts false false with receiverNonEscaping := false } = .fallback := by decide
example : route { cleanFacts false false with singleArgument := false } = .fallback := by decide

example : route { cleanFacts true true with receiverShape := .nullAssertedName } =
    .nullMergedPrimitiveCompare := by decide
example : receiverShapeFromCode 99 = .other := by decide
example : routeCode .fallback = 0 := by decide
example : routeCode .directPrimitiveCompare = 1 := by decide
example : routeCode .nullMergedPrimitiveCompare = 2 := by decide

end ParserProofs.Tests.ComparableCharCompareTo
