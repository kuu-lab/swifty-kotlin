import ParserProofs.InheritedNestedClassifiers
import ParserProofs.Runtime.InheritedNestedClassifiers

namespace ParserProofs.Tests.InheritedNestedClassifiers

open ParserProofs.InheritedNestedClassifiers
open ParserProofs.Runtime.InheritedNestedClassifiers

private def scan (tokens : List Nat) : ScanResult :=
  run ⟨((tokens.map UInt64.ofNat).toArray)⟩

-- Encoding round trip: one owner with one accessible public candidate
-- produces the match, no next owners, and marks the owner visited.
example :
    scan [
      0,
      1,
      200, 0,
      1, 300, kindClass, 1, 200, 0, 0, visibilityPublic, 1
    ] = ⟨1, #[1, 300, 0, 1, 200]⟩ := by
  native_decide

-- An inaccessible-only owner yields no match but expands into its class
-- supertype, so the host continues the walk one tier deeper.
example :
    scan [
      0,
      1,
      200, 1, 400, kindClass,
      1, 300, kindClass, 1, 200, 0, 0, visibilityPrivate, 0
    ] = ⟨1, #[0, 1, 400, 1, 200]⟩ := by
  native_decide

-- An owner already in the visited list is skipped without expansion, and
-- the visited list passes through unchanged.
example :
    scan [
      1, 200,
      1,
      200, 1, 400, kindClass,
      0
    ] = ⟨1, #[0, 0, 1, 200]⟩ := by
  native_decide

-- Two owners in one tier contribute matches in pending order, each keeping
-- lookup order; visited accumulates newest first.
example :
    scan [
      0,
      2,
      200, 0,
      2, 300, kindClass, 1, 200, 0, 0, visibilityPublic, 1,
         301, kindClass, 1, 200, 0, 0, visibilityPublic, 1,
      400, 0,
      1, 500, kindClass, 1, 400, 0, 0, visibilityPublic, 1
    ] = ⟨1, #[3, 300, 301, 500, 0, 2, 400, 200]⟩ := by
  native_decide

-- An expect declaration with an actual counterpart is filtered out over the
-- transport; the one without an actual stays.
example :
    scan [
      0,
      1,
      200, 0,
      2, 300, kindClass, 1, 200, 1, 1, visibilityPublic, 1,
         301, kindClass, 1, 200, 1, 0, visibilityPublic, 1
    ] = ⟨1, #[1, 301, 0, 1, 200]⟩ := by
  native_decide

-- A candidate without a parent link never matches, even when its raw parent
-- word happens to equal the owner.
example :
    scan [
      0,
      1,
      200, 0,
      1, 300, kindClass, 0, 200, 0, 0, visibilityPublic, 1
    ] = ⟨1, #[0, 0, 1, 200]⟩ := by
  native_decide

-- Sign-extended negative host symbols round-trip bit-exactly: the owner,
-- the parent link, and the match all carry the sign-extended two's
-- complement encoding of a negative 32-bit raw value, and equality still
-- lines up.
example :
    scan [
      0,
      1,
      18446744073709551611, 0,
      1, 18446744073709551609, kindClass, 1, 18446744073709551611, 0, 0, visibilityPublic, 1
    ] = ⟨1, #[1, 18446744073709551609, 0, 1, 18446744073709551611]⟩ := by
  native_decide

-- Truncated input is rejected with valid = 0 rather than a wrong answer.
example : scan [0, 1, 200] = ⟨0, #[]⟩ := by
  native_decide

-- Trailing words past the declared records are rejected with valid = 0.
example :
    scan [
      0,
      1,
      200, 0,
      0,
      999
    ] = ⟨0, #[]⟩ := by
  native_decide

end ParserProofs.Tests.InheritedNestedClassifiers
