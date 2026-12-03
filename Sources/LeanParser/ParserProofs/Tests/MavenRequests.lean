import ParserProofs.MavenRequests

namespace ParserProofs.Tests.MavenRequests

open ParserProofs.MavenVersion
open ParserProofs.MavenRequests

private def request (parts : List Nat) (strict : Bool := false) : MRRequest :=
  { parts := parts.map Part.number, strict }

-- Without strict requests, the first request that attains the maximum wins.
example : mrSelect #[request [1], request [2], request [2]] = some 1 := by native_decide

-- A strict request wins even when an ordinary request is newer.
example : mrSelect #[request [2], request [1] true] = some 1 := by native_decide

-- Multiple strict requests use the first maximum inside the strict subsequence.
example : mrSelect #[request [3], request [1] true, request [2] true, request [2] true] = some 2 := by
  native_decide

-- Comparison-equal requests keep distinct positions; the first one is selected.
example : mrSelect #[request [1], request [1]] = some 0 := by native_decide
example : mrSelect #[request [0], request [1], request [1]] = some 1 := by native_decide

end ParserProofs.Tests.MavenRequests
