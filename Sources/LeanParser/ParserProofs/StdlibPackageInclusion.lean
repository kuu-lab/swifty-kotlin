/-! Minimal-profile stdlib package inclusion decisions. -/
namespace ParserProofs.StdlibPackageInclusion

abbrev SPBytes := List UInt8

structure SPInput where
  /-- `0` is the full profile; every other value is minimal. -/
  profile : Nat
  exactExcluded : List SPBytes
  prefixExcluded : List SPBytes
  packages : List SPBytes
  deriving DecidableEq

private def utf8 (text : String) : SPBytes := text.toUTF8.toList

/-- A hierarchical exclusion matches the package itself or a `.`-separated
child package, never a sibling that merely shares leading characters. -/
def spPrefixMatches (excludedPrefix package : SPBytes) : Bool :=
  excludedPrefix == package ||
    (package.take excludedPrefix.length == excludedPrefix &&
      match package.drop excludedPrefix.length with
      | 46 :: _ => true
      | _ => false)

def spExcluded (input : SPInput) (package : SPBytes) : Bool :=
  input.exactExcluded.contains package ||
    input.prefixExcluded.any fun excludedPrefix => spPrefixMatches excludedPrefix package

/-- Package inclusion decisions in input order. -/
def spDecisions (input : SPInput) : List Bool :=
  input.packages.map fun package =>
    if input.profile == 0 then true else !(spExcluded input package)

theorem spFull_accepts_all (exactExcluded prefixExcluded : List SPBytes) (packages : List SPBytes) :
    spDecisions ⟨0, exactExcluded, prefixExcluded, packages⟩ =
      packages.map (fun _ => true) := by
  simp [spDecisions]

theorem spPrefix_matches_dot_child (excludedPrefix suffix : SPBytes) :
    spPrefixMatches excludedPrefix (excludedPrefix ++ 46 :: suffix) = true := by
  simp [spPrefixMatches]

theorem spPrefix_boundary_concrete :
    spDecisions {
      profile := 1,
      exactExcluded := [],
      prefixExcluded := [utf8 "kotlin.test"],
      packages := [utf8 "kotlin.test", utf8 "kotlin.test.assertions", utf8 "kotlin.testing"]
    } = [false, false, true] := by
  native_decide

theorem spExact_does_not_propagate_concrete :
    spDecisions {
      profile := 1,
      exactExcluded := [utf8 "kotlinx.atomicfu"],
      prefixExcluded := [],
      packages := [utf8 "kotlinx.atomicfu", utf8 "kotlinx.atomicfu.locks"]
    } = [false, true] := by
  native_decide

theorem spOutput_order_is_input_order_concrete :
    spDecisions {
      profile := 1,
      exactExcluded := [],
      prefixExcluded := [utf8 "kotlin.test"],
      packages := [utf8 "kotlin.testing", utf8 "kotlin.test.assertions", utf8 "kotlin.collections"]
    } = [true, false, true] := by
  native_decide

end ParserProofs.StdlibPackageInclusion
