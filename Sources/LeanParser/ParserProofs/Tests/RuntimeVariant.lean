import ParserProofs.StdlibRuntimeSupport

namespace ParserProofs.Tests.RuntimeVariant

open ParserProofs.RuntimeVariant

private def variant (category usage platform environment elements : Nat) : RVVariant :=
  { category, usage, platform, environment, elements }

-- Android (4+2) beats plain JVM (2) and omitted platform (1).
example : rvSelect #[variant 1 1 2 0 1, variant 1 1 1 1 2, variant 1 1 0 0 1] = some 1 := by native_decide

-- Omitted category/elements use their defaults; omitted platform is eligible.
example : rvSelect #[variant 0 1 0 0 0] = some 0 := by native_decide

-- Ties keep input order.
example : rvSelect #[variant 1 1 1 1 1, variant 1 1 1 1 2] = some 0 := by native_decide

-- Wrong usage/category/platform/elements are not candidates.
example : rvSelect #[variant 1 2 1 1 1, variant 2 1 1 1 1, variant 1 1 3 1 1, variant 1 1 1 1 3] = none := by
  native_decide

-- A standard JVM environment lowers the score but remains eligible.
example : rvSelect #[variant 1 1 2 2 1, variant 1 1 0 0 1] = some 0 := by native_decide

end ParserProofs.Tests.RuntimeVariant
