set_option warningAsError true

namespace ParserProofs.AndroidSDKVersion

abbrev AVBytes := List UInt8

def avDot : UInt8 := 0x2E
def avPlus : UInt8 := 0x2B
def avMinus : UInt8 := 0x2D

/-- Split at ASCII dots with Swift's default `split(separator:)` behavior:
empty components are omitted. -/
def avSplitLoop : List UInt8 → List UInt8 → List AVBytes → List AVBytes
  | [], current, reversed =>
    (if current.isEmpty then reversed else current.reverse :: reversed).reverse
  | byte :: rest, current, reversed =>
    if byte == avDot then
      avSplitLoop rest [] (if current.isEmpty then reversed else current.reverse :: reversed)
    else
      avSplitLoop rest (byte :: current) reversed

def avSplit (bytes : AVBytes) : List AVBytes :=
  avSplitLoop bytes [] []

def avIsDigit (byte : UInt8) : Bool :=
  byte.toNat >= 48 && byte.toNat <= 57

def avDigitValue (byte : UInt8) : Nat :=
  byte.toNat - 48

def avUnsignedValue (bytes : List UInt8) : Nat :=
  bytes.foldl (fun value byte => value * 10 + avDigitValue byte) 0

def avValidDigits (bytes : List UInt8) : Bool :=
  !bytes.isEmpty && bytes.all avIsDigit

def avPositiveMagnitudeValid (magnitude : Nat) : Bool :=
  magnitude <= 9223372036854775807

def avNegativeMagnitudeValid (magnitude : Nat) : Bool :=
  magnitude <= 9223372036854775808

/-- Decimal component parsing matching Swift's `Int(component) ?? -1` for the
SDK-version alphabet, including explicit signs and 64-bit overflow rejection. -/
def avParseComponent (bytes : List UInt8) : Int :=
  match bytes with
  | [] => -1
  | sign :: digits =>
    if sign == avPlus || sign == avMinus then
      if avValidDigits digits then
        let magnitude := avUnsignedValue digits
        if sign == avMinus then
          if avNegativeMagnitudeValid magnitude then -(Int.ofNat magnitude) else -1
        else
          if avPositiveMagnitudeValid magnitude then Int.ofNat magnitude else -1
      else
        -1
    else if avValidDigits bytes then
      let magnitude := avUnsignedValue bytes
      if avPositiveMagnitudeValid magnitude then Int.ofNat magnitude else -1
    else
      -1

def avComponents (bytes : AVBytes) : List Int :=
  (avSplit bytes).map avParseComponent

def avStripReversedZeros : List Int → List Int
  | [] => []
  | value :: rest =>
    if value = 0 then avStripReversedZeros rest else value :: rest

def avNormalizeComponents (components : List Int) : List Int :=
  (avStripReversedZeros components.reverse).reverse

def avNormalized (bytes : AVBytes) : List Int :=
  avNormalizeComponents (avComponents bytes)

def avPlatformVersionMatches (lhs rhs : AVBytes) : Bool :=
  lhs == rhs || avNormalized lhs == avNormalized rhs

def avComponentAt (components : List Int) (index : Nat) : Int :=
  components.getD index (-1)

def avCompareComponentsLoop (lhs rhs : List Int) (index : Nat) : Nat → Ordering
  | 0 => .eq
  | fuel + 1 =>
    let lv := avComponentAt lhs index
    let rv := avComponentAt rhs index
    if lv == rv then
      avCompareComponentsLoop lhs rhs (index + 1) fuel
    else if lv < rv then
      .lt
    else
      .gt

def avComponentsOrdering (lhs rhs : List Int) : Ordering :=
  avCompareComponentsLoop lhs rhs 0 (max lhs.length rhs.length)

def avBytesLess : AVBytes → AVBytes → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | left :: leftRest, right :: rightRest =>
    if left == right then
      avBytesLess leftRest rightRest
    else
      left.toNat < right.toNat

/-- Strict ascending version order. Missing and non-numeric components both
use Swift's -1 sentinel; equal component vectors fall back to the original
string's lexicographic order. -/
def avVersionAscending (lhs rhs : AVBytes) : Bool :=
  match avComponentsOrdering (avComponents lhs) (avComponents rhs) with
  | .lt => true
  | .gt => false
  | .eq => avBytesLess lhs rhs

structure BuildToolsCandidate where
  version : AVBytes
  matchesRequested : Bool

inductive BuildToolsPlan where
  | useRequested
  | missingRequested (installed : List Nat)
  | probe (order : List Nat) (fallback : Nat)
  | empty
  deriving DecidableEq

def avBuildToolsPlan (requested : Bool) (candidates : List BuildToolsCandidate) : BuildToolsPlan :=
  if requested && candidates.any (·.matchesRequested) then
    .useRequested
  else
    let order := (candidates.zipIdx.mergeSort fun (lhs, _) (rhs, _) =>
      !avVersionAscending lhs.version rhs.version).map Prod.snd
    if requested then
      .missingRequested order
    else
      match order with
      | [] => .empty
      | newest :: _ => .probe order newest

def avBuildToolsSelection (executable : Option Nat) (fallback : Nat) : Nat :=
  executable.getD fallback

def avBytes (text : String) : AVBytes := text.toUTF8.toList

theorem avNormalizeComponents_appending_zero_is_noop (components : List Int) :
    avNormalizeComponents (components ++ [0]) = avNormalizeComponents components := by
  unfold avNormalizeComponents
  simp [List.reverse_append, avStripReversedZeros]

theorem avPlatform_match_normalizes_trailing_zero :
    avPlatformVersionMatches (avBytes "35") (avBytes "35.0") = true ∧
    avPlatformVersionMatches (avBytes "35.0") (avBytes "35") = true := by
  native_decide

theorem avPlatform_match_preserves_significant_digits :
    avPlatformVersionMatches (avBytes "35.1") (avBytes "35") = false ∧
    avPlatformVersionMatches (avBytes "35.0.1") (avBytes "35") = false := by
  native_decide

theorem avOrdering_compares_numeric_components_not_width :
    avVersionAscending (avBytes "9.0.0") (avBytes "10.0.0") = true ∧
    avVersionAscending (avBytes "10.0.0") (avBytes "9.0.0") = false := by
  native_decide

theorem avOrdering_missing_and_nonnumeric_use_sentinel :
    avVersionAscending (avBytes "35") (avBytes "35.0") = true ∧
    avVersionAscending (avBytes "35.x") (avBytes "35.0") = true ∧
    avVersionAscending (avBytes "35.0") (avBytes "35.x") = false := by
  native_decide

theorem avOrdering_numeric_tie_uses_original_spelling :
    avVersionAscending (avBytes "35.0") (avBytes "35.00") = true ∧
    avVersionAscending (avBytes "35.00") (avBytes "35.0") = false ∧
    avVersionAscending (avBytes "35.0") (avBytes "35.0") = false := by
  native_decide

example : avBuildToolsPlan true [⟨avBytes "9.0", true⟩, ⟨avBytes "10.0", false⟩] =
    .useRequested := by native_decide

example : avBuildToolsPlan true [⟨avBytes "9.0", false⟩, ⟨avBytes "10.0", false⟩] =
    .missingRequested [1, 0] := by native_decide

example : avBuildToolsPlan false [⟨avBytes "9.0", false⟩, ⟨avBytes "10.0", false⟩] =
    .probe [1, 0] 1 := by native_decide

example : avBuildToolsPlan false [] = .empty ∧
    avBuildToolsPlan true [] = .missingRequested [] := by native_decide

theorem avBuildToolsSelection_prefers_executable (executable fallback : Nat) :
    avBuildToolsSelection (some executable) fallback = executable := rfl

theorem avBuildToolsSelection_uses_fallback_without_executable (fallback : Nat) :
    avBuildToolsSelection none fallback = fallback := rfl

end ParserProofs.AndroidSDKVersion
