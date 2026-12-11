import ParserProofs.UnicodeCanonicalNormalization
import ParserProofs.UnicodeCaseMapping
import ParserProofs.UnicodeGrapheme

namespace ParserProofs.MavenVersion

open ParserProofs.UnicodeCanonicalNormalization
open ParserProofs.UnicodeCaseMapping
open ParserProofs.UnicodeGrapheme

/-- Swift tokenizes the spelling and supplies numeric values or lowercase NFC UTF-8. -/
inductive Part where
  | number (value : Nat)
  | word (key : List UInt8)
  deriving DecidableEq

def qualifierRanks : List (List UInt8 × Nat) :=
  ([("dev", 0), ("rc", 2), ("snapshot", 3), ("final", 4), ("ga", 5),
    ("release", 6), ("sp", 7)] : List (String × Nat)).map
      fun (word, rank) => (word.toUTF8.data.toList, rank)

def qualifierRank (key : List UInt8) : Nat :=
  (qualifierRanks.lookup key).getD 1

def comparePart : Part → Part → Ordering
  | .number left, .number right => compare left right
  | .word left, .word right =>
    (compare (qualifierRank left) (qualifierRank right)).then (compare left right)
  | .word _, .number _ => .lt
  | .number _, .word _ => .gt

def compareExtra : Part → Ordering
  | .number _ => .gt
  | .word _ => .lt

def compareVersion : List Part → List Part → Ordering
  | [], [] => .eq
  | [], right :: _ => (compareExtra right).swap
  | left :: _, [] => compareExtra left
  | left :: leftRest, right :: rightRest =>
    match comparePart left right with
    | .eq => compareVersion leftRest rightRest
    | order => order

structure VersionToken where
  chars : List Char
  isDigit : Bool
  deriving Repr, BEq, DecidableEq

def isAsciiDigitChar (char : Char) : Bool :=
  48 <= char.toNat && char.toNat <= 57

def isSingletonChar (cluster : List Char) (expected : Char) : Bool :=
  cluster == [expected]

def isVersionSeparatorCluster (cluster : List Char) : Bool :=
  isSingletonChar cluster '.' || isSingletonChar cluster '-' ||
    isSingletonChar cluster '_' || isSingletonChar cluster '+'

def clusterIsAsciiDigit (cluster : List Char) : Bool :=
  match cluster with
  | [char] => isAsciiDigitChar char
  | _ => false

def continuesGraphemeCluster (currentRev : List Char) (char : Char) : Bool :=
  if isGraphemeContinuation char.toNat then
    true
  else
    match currentRev with
    | [] => false
    | previous :: _ =>
      if isPrepend previous.toNat then
        true
      else if isZWJ previous.toNat && isExtendedPictographic char.toNat then
        true
      else
        isRegionalIndicator char.toNat && isRegionalIndicator previous.toNat &&
          (currentRev.filter fun item => isRegionalIndicator item.toNat).length % 2 == 1

def prependGraphemeCluster (clustersRev : List (List Char)) (currentRev : List Char) : List (List Char) :=
  if currentRev == [] then clustersRev else currentRev.reverse :: clustersRev

def graphemeClusterLoop : List Char → List Char → List (List Char) → List (List Char)
  | [], currentRev, clustersRev => prependGraphemeCluster clustersRev currentRev
  | char :: rest, currentRev, clustersRev =>
    if currentRev == [] then
      graphemeClusterLoop rest [char] clustersRev
    else if continuesGraphemeCluster currentRev char then
      graphemeClusterLoop rest (char :: currentRev) clustersRev
    else
      graphemeClusterLoop rest [char] (prependGraphemeCluster clustersRev currentRev)

def graphemeClusters (text : String) : List (List Char) :=
  (graphemeClusterLoop text.toList [] []).reverse

def prependVersionToken (tokensRev : List VersionToken) (charsRev : List Char) (isDigit : Bool) : List VersionToken :=
  if charsRev == [] then tokensRev else ⟨charsRev.reverse, isDigit⟩ :: tokensRev

def scanVersionClusters :
    List (List Char) → List Char → Bool → List VersionToken → List VersionToken
  | [], currentRev, isDigit, tokensRev => prependVersionToken tokensRev currentRev isDigit
  | cluster :: rest, currentRev, currentIsDigit, tokensRev =>
    if isVersionSeparatorCluster cluster then
      scanVersionClusters rest [] false (prependVersionToken tokensRev currentRev currentIsDigit)
    else
      let isDigit := clusterIsAsciiDigit cluster
      if currentRev == [] then
        scanVersionClusters rest cluster.reverse isDigit tokensRev
      else if isDigit == currentIsDigit then
        scanVersionClusters rest (cluster.reverse ++ currentRev) currentIsDigit tokensRev
      else
        scanVersionClusters rest cluster.reverse isDigit (prependVersionToken tokensRev currentRev currentIsDigit)

def versionTokens (version : String) : List VersionToken :=
  (scanVersionClusters (graphemeClusters version) [] false []).reverse

def lowerNFCC (chars : List Char) : List Char :=
  normalizeNFCChars (chars.flatMap lowerScalars)

def tokenKeyBytes (chars : List Char) : List UInt8 :=
  (String.ofList (lowerNFCC chars)).toUTF8.data.toList

def intMaxValue : Nat := 9223372036854775807

def asciiDigitValue (char : Char) : Nat :=
  char.toNat - 48

def parseAsciiDigits : List Char → Nat → Option Nat
  | [], value => some value
  | char :: rest, value =>
    let digit := asciiDigitValue char
    if value > (intMaxValue - digit) / 10 then
      none
    else
      parseAsciiDigits rest (value * 10 + digit)

def encodeVersionToken (token : VersionToken) : Part :=
  if token.isDigit then
    match parseAsciiDigits token.chars 0 with
    | some value => .number value
    | none => .word (tokenKeyBytes token.chars)
  else
    .word (tokenKeyBytes token.chars)

def encodeVersion (version : String) : List Part :=
  (versionTokens version).map encodeVersionToken

def encodePartWords : Part → List Nat
  | .number value => [0, value]
  | .word key => key.length :: key.map UInt8.toNat

def encodedVersionWords (version : String) : List Nat :=
  (encodeVersion version).flatMap encodePartWords

theorem empty_and_separator_only_versions_have_no_tokens :
    encodeVersion "" = [] ∧ encodeVersion ".-_+" = [] := by native_decide

theorem digit_letter_boundaries_split_tokens :
    encodeVersion "1RC1" = [.number 1, .word "rc".toUTF8.data.toList, .number 1] := by native_decide

theorem lowercase_and_nfc_encoding_compose_before_comparison :
    encodeVersion "1-É" = encodeVersion "1-e\u0301" ∧
    encodeVersion "1-Ä" = encodeVersion "1-a\u0308" := by native_decide

theorem unicode_case_expansion_and_compatibility_boundaries :
    encodeVersion "1-İ" = encodeVersion "1-i\u0307" ∧
    encodedVersionWords "1-ﬁ" ≠ encodedVersionWords "1-fi" := by native_decide

theorem grapheme_cluster_digit_boundary_instance :
    encodeVersion "1️⃣" = [.word "1️⃣".toUTF8.data.toList] := by native_decide

theorem non_ascii_utf8_bytes_are_preserved_instance :
    encodeVersion "1-🙂" = [.number 1, .word [0xF0, 0x9F, 0x99, 0x82]] := by native_decide

theorem integer_overflow_keeps_word_encoding_instance :
    encodeVersion (String.ofList (List.replicate 25 '9')) =
      [.word (String.ofList (List.replicate 25 '9')).toUTF8.data.toList] := by native_decide

end ParserProofs.MavenVersion
