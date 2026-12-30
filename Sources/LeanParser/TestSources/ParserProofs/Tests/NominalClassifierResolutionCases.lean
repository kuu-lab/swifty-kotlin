import SemaProofs.QualifiedClassifierPlans
import ParserProofs.Runtime.InheritedNestedClassifiers
import ParserProofs.SemaLookupImport

section

/- Original module: InheritedNestedClassifiers. -/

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
  decide

-- An inaccessible-only owner yields no match but expands into its class
-- supertype, so the host continues the walk one tier deeper.
example :
    scan [
      0,
      1,
      200, 1, 400, kindClass,
      1, 300, kindClass, 1, 200, 0, 0, visibilityPrivate, 0
    ] = ⟨1, #[0, 1, 400, 1, 200]⟩ := by
  decide

-- An owner already in the visited list is skipped without expansion, and
-- the visited list passes through unchanged.
example :
    scan [
      1, 200,
      1,
      200, 1, 400, kindClass,
      0
    ] = ⟨1, #[0, 0, 1, 200]⟩ := by
  decide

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
  decide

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
  decide

-- A candidate without a parent link never matches, even when its raw parent
-- word happens to equal the owner.
example :
    scan [
      0,
      1,
      200, 0,
      1, 300, kindClass, 0, 200, 0, 0, visibilityPublic, 1
    ] = ⟨1, #[0, 0, 1, 200]⟩ := by
  decide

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
  decide

-- Truncated input is rejected with valid = 0 rather than a wrong answer.
example : scan [0, 1, 200] = ⟨0, #[]⟩ := by
  decide

-- Trailing words past the declared records are rejected with valid = 0.
example :
    scan [
      0,
      1,
      200, 0,
      0,
      999
    ] = ⟨0, #[]⟩ := by
  decide


-- Counted readers keep exact order, consume only declared words, and reject truncation.
#guard (parseCandidates [99] 0).map (fun (xs, rest) => (xs.length, rest)) == some (0, [99])
#guard (parseCandidates [300, kindClass, 1, 200, 0, 0, visibilityPublic, 1,
  301, kindClass, 0, 200, 1, 1, visibilityPrivate, 0, 99] 2).map
  (fun (xs, rest) => (xs.map (·.symbol), rest)) == some ([300, 301], [99])
#guard (parseCandidates [300, kindClass, 1, 200, 0, 0, visibilityPublic] 1).isNone
#guard (parseSupers [400, kindClass, 500, kindClass, 99] 2) == some ([(400, kindClass), (500, kindClass)], [99])
#guard (parseSupers [99] 0) == some ([], [99])
#guard (parseSupers [400] 1).isNone
#guard (parseOwners [200, 0, 0, 400, 0, 0, 99] 2).map
  (fun (xs, rest) => (xs.map (·.symbol), rest)) == some ([200, 400], [99])
#guard (parseOwners [99] 0).map (fun (xs, rest) => (xs.length, rest)) == some (0, [99])
#guard (parseOwners [200, 0] 1).isNone

end ParserProofs.Tests.InheritedNestedClassifiers

end

section

/- Original module: ImportedNominalLayoutValidation. -/

namespace ParserProofs.Tests.ImportedNominalLayoutValidation

open ParserProofs.ImportedNominalLayoutValidation
open ParserProofs.JSONRPCFrame (ByteInput)

private def dimension (value : String) (maximum : Nat := 1000000) : Bool :=
  let bytes := ByteInput.ofArray value.toUTF8
  validIndex bytes 0 bytes.size maximum

private def slots (value : String) (requiresV2 : Bool := false) (maximum : Nat := 1000000) : Bool :=
  validateSlots (ByteInput.ofArray value.toUTF8) requiresV2 maximum

example : dimension "+1000000" = true := by decide
example : dimension "-0" = true := by decide
example : dimension "1000001" = false := by decide
example : dimension "9223372036854775808" = false := by decide
example : dimension "-1" = false := by decide
example : dimension "" = false := by decide

example : slots ",missing,@-0,,earlier@bad@1000000," = true := by decide
example : slots "earlier@1000000@1000001" = false := by decide
example : slots "a@1,b@" = false := by decide
example : slots ",a,,b," false 2 = true := by decide
example : slots ",a,,b,c," false 2 = false := by decide
example : slots "v2:|a|b||c" true 2 = false := by decide
example : slots "v2:||" true 0 = true := by decide
example : slots "v2:a#F2<I,I>@1|b@+2" true = true := by decide
example : slots "v2:a@-1|b@2" true = false := by decide
example : slots "v2:a@-1|b@2" false = true := by decide
example : slots "a@0,b@1" true = false := by decide
example : slots "a@0,b@1" false = true := by decide

end ParserProofs.Tests.ImportedNominalLayoutValidation

end
