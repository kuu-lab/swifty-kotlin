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

def spIncludes (input : SPInput) (package : SPBytes) : Bool :=
  input.profile == 0 || !(spExcluded input package)

/-- Package inclusion decisions in input order. -/
def spDecisions (input : SPInput) : List Bool :=
  input.packages.map (spIncludes input)

private def packageMarker : List UInt64 :=
  ("package ".toUTF8.toList).map fun byte => UInt64.ofNat byte.toNat

private def lineSuffix : List UInt64 → SPBytes → SPBytes
  | 13 :: 10 :: rest, reversed => lineSuffix rest (10 :: 13 :: reversed)
  | 10 :: _, reversed => reversed.reverse
  | word :: rest, reversed => lineSuffix rest (UInt8.ofNat word.toNat :: reversed)
  | [], reversed => reversed.reverse

private def firstPackageSuffix : List UInt64 → Bool → SPBytes
  | 13 :: 10 :: rest, _ => firstPackageSuffix rest false
  | 10 :: rest, _ => firstPackageSuffix rest true
  | word :: rest, lineStart =>
    if lineStart && packageMarker.isPrefixOf (word :: rest) then
      lineSuffix ((word :: rest).drop packageMarker.length) []
    else
      firstPackageSuffix rest false
  | [], _ => []

private def foundationWhitespace (c : Char) : Bool :=
  let n := c.toNat
  n == 0x09 || n == 0x20 || n == 0xA0 || n == 0x1680 ||
    (0x2000 <= n && n <= 0x200B) || n == 0x202F || n == 0x205F || n == 0x3000

private def trimMatching (chars : List Char) (predicate : Char → Bool) : List Char :=
  ((chars.dropWhile predicate).reverse.dropWhile predicate).reverse

/- The Swift transport sets bit 8 on ASCII bytes whose character spans more
   than one scalar. The marker must end on a Swift Character boundary. CRLF
   also forms one Character, so only a bare LF delimits a line. -/
def spDeclaredPackage (source : List UInt64) : SPBytes :=
  match String.fromUTF8? ⟨(firstPackageSuffix source true).toArray⟩ with
  | none => []
  | some suffix =>
    let chars := trimMatching suffix.toList foundationWhitespace
    utf8 (String.mk (trimMatching chars (· == ';')))

theorem spDeclaredPackage_first_match_concrete :
    spDeclaredPackage
      (("\n package ignored\npackage \u00a0kotlin.test;;\t\npackage kotlin.io\n".toUTF8.toList).map
        fun byte => UInt64.ofNat byte.toNat) = utf8 "kotlin.test" := by
  native_decide

theorem spDeclaredPackage_crlf_is_one_character_concrete :
    spDeclaredPackage
      (("header\r\npackage kotlin.test\r\n".toUTF8.toList).map
        fun byte => UInt64.ofNat byte.toNat) = [] := by
  native_decide

theorem spFull_accepts_all (exactExcluded prefixExcluded : List SPBytes) (packages : List SPBytes) :
    spDecisions ⟨0, exactExcluded, prefixExcluded, packages⟩ =
      packages.map (fun _ => true) := by
  simp [spDecisions, spIncludes]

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
