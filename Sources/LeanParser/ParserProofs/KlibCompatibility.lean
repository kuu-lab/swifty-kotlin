import Init.Omega

set_option warningAsError true

namespace ParserProofs.KlibCompatibility

/-- Largest value accepted by Swift's 64-bit `Int` on the supported hosts. -/
def swiftIntMax : Nat := 9223372036854775807
def decimalOverflow : Nat := swiftIntMax + 1

def asciiZero : Nat := 48
def asciiNine : Nat := 57
def asciiDot : Nat := 46
def asciiComma : Nat := 44
def asciiSpace : Nat := 32

structure Version where
  major : Nat
  minor : Nat
  patch : Nat
  deriving DecidableEq, Repr

inductive CompatibilityDecision where
  | supported
  | missingAbi
  | invalidAbi
  | unsupportedAbi
  | unsupportedSignatures
  deriving DecidableEq, Repr

def isAsciiDigit (unit : Nat) : Bool :=
  asciiZero ≤ unit && unit ≤ asciiNine

/-- Decimal accumulation saturated at `decimalOverflow`. Saturating keeps malformed
    very long tokens small while preserving every value in the Swift `Int` range. -/
def decimalValueSaturated : List Nat → Nat → Nat
  | [], value => value
  | unit :: rest, value =>
    decimalValueSaturated rest (min decimalOverflow (value * 10 + (unit - asciiZero)))

def parseDecimal (units : List Nat) : Option Nat :=
  if units.isEmpty || !units.all isAsciiDigit then
    none
  else
    let value := decimalValueSaturated units 0
    if value == decimalOverflow then none else some value

/-- Split on dots while retaining empty fields, matching Swift's
    `split(separator:omittingEmptySubsequences: false)`. -/
def splitDotsLoop : List Nat → List Nat → List (List Nat) → List (List Nat)
  | [], current, completed => (current.reverse :: completed).reverse
  | 46 :: rest, current, completed =>
    splitDotsLoop rest [] (current.reverse :: completed)
  | unit :: rest, current, completed =>
    splitDotsLoop rest (unit :: current) completed

def splitDots (units : List Nat) : List (List Nat) :=
  splitDotsLoop units [] []

def takeDigits : List Nat → List Nat
  | [] => []
  | unit :: rest =>
    if isAsciiDigit unit then unit :: takeDigits rest else []

def dropDigits : List Nat → List Nat
  | [] => []
  | unit :: rest =>
    if isAsciiDigit unit then dropDigits rest else unit :: rest

def parseAbiParts (majorUnits minorUnits patchUnits : List Nat) : Option Version := do
  let major ← parseDecimal majorUnits
  let minor ← parseDecimal minorUnits
  let patchDigits := takeDigits patchUnits
  let suffix := dropDigits patchUnits
  if patchDigits.isEmpty || !suffix.isEmpty then
    none
  else
    let patch ← parseDecimal patchDigits
    some ⟨major, minor, patch⟩

/-- ABI versions are strict two- or three-component decimal versions. Unlike
    compiler versions, a patch suffix is never accepted. -/
def parseAbiVersion (units : List Nat) : Option Version :=
  match splitDots units with
  | [major, minor] => parseAbiParts major minor [asciiZero]
  | [major, minor, patch] => parseAbiParts major minor patch
  | _ => none

def versionLE (left right : Version) : Bool :=
  left.major < right.major ||
    (left.major == right.major &&
      (left.minor < right.minor ||
        (left.minor == right.minor &&
          (left.patch < right.patch ||
            (left.patch == right.patch && left.minor == right.minor && left.major == right.major)))))

def versionInSupportedRange (version : Version) : Bool :=
  versionLE ⟨2, 3, 0⟩ version && versionLE version ⟨2, 4, 0⟩

theorem versionLE_lexicographic (left right : Version) :
    versionLE left right = true ↔
      left.major < right.major ∨
        (left.major = right.major ∧ left.minor < right.minor) ∨
          (left.major = right.major ∧ left.minor = right.minor ∧ left.patch ≤ right.patch) := by
  simp [versionLE, Bool.or_eq_true, Bool.and_eq_true, beq_iff_eq]
  omega

def isSignatureSeparator (unit : Nat) : Bool :=
  unit == asciiComma || unit == asciiSpace

private def finishSignatureToken (current : List Nat) (completed : List (List Nat)) : List (List Nat) :=
  if current.isEmpty then completed else current.reverse :: completed

/-- Split on commas and spaces, dropping empty tokens as Swift's
    `split(whereSeparator:)` does by default. -/
def splitSignatureTokensLoop : List Nat → List Nat → List (List Nat) → List (List Nat)
  | [], current, completed => (finishSignatureToken current completed).reverse
  | unit :: rest, current, completed =>
    if isSignatureSeparator unit then
      splitSignatureTokensLoop rest [] (finishSignatureToken current completed)
    else
      splitSignatureTokensLoop rest (unit :: current) completed

def splitSignatureTokens (units : List Nat) : List (List Nat) :=
  splitSignatureTokensLoop units [] []

def validSignatureToken (token : List Nat) : Bool :=
  (parseDecimal token).isSome

def signatureValues (tokens : List (List Nat)) : List Nat :=
  tokens.filterMap parseDecimal

def signaturesSupported (units : List Nat) : Bool :=
  let tokens := splitSignatureTokens units
  !tokens.isEmpty && tokens.all validSignatureToken &&
    (signatureValues tokens).any (fun value => value == 1 || value == 2)

theorem signaturesSupported_valid_tokens_and_supported_version {units : List Nat}
    (supported : signaturesSupported units = true) :
    (¬splitSignatureTokens units = [] ∧
      ∀ token ∈ splitSignatureTokens units, validSignatureToken token = true) ∧
      ∃ value ∈ signatureValues (splitSignatureTokens units), value = 1 ∨ value = 2 := by
  simp [signaturesSupported] at supported
  exact supported

/-- Compatibility of the raw manifest strings. `none` for signatures is the
    omitted property and defaults to version 1 before any validation. -/
def compatibilityDecision (abi : Option (List Nat)) (signatures : Option (List Nat)) :
    CompatibilityDecision :=
  match abi with
  | none => .missingAbi
  | some abiUnits =>
    match parseAbiVersion abiUnits with
    | none => .invalidAbi
    | some version =>
      if versionInSupportedRange version then
        if signaturesSupported (signatures.getD [asciiZero + 1]) then
          .supported
        else
          .unsupportedSignatures
      else
        .unsupportedAbi

theorem decimal_examples :
    parseDecimal [] = none ∧ parseDecimal [asciiZero] = some 0 ∧
      parseDecimal [asciiZero + 1, asciiZero + 2] = some 12 ∧
      parseDecimal [asciiZero + 1, 65] = none := by
  decide

theorem abi_range_examples :
    (compatibilityDecision (some [50, 46, 51, 46, 48]) none == .supported) &&
    (compatibilityDecision (some [50, 46, 52, 46, 48]) none == .supported) &&
    (compatibilityDecision (some [50, 46, 50, 46, 57]) none == .unsupportedAbi) &&
    (compatibilityDecision (some [50, 46, 52, 46, 49]) none == .unsupportedAbi) := by
  decide

theorem omitted_signatures_default_to_v1 :
    compatibilityDecision (some [50, 46, 52, 46, 48]) none = .supported := rfl

theorem missing_abi_precedes_signature_validation :
    compatibilityDecision none (some [98, 97, 100]) = .missingAbi := rfl

theorem abi_precedes_signature_validation :
    compatibilityDecision (some [51, 46, 48, 46, 48]) (some [98, 97, 100]) = .unsupportedAbi := rfl

/-- The successful path keeps the two independent gates together: the parsed ABI is
    inside the closed 2.3.0–2.4.0 interval and the raw signature list contains a
    supported numeric token. -/
theorem supported_decision_has_valid_components {abi signatures : Option (List Nat)}
    (supported : compatibilityDecision abi signatures = .supported) :
    (∃ abiUnits version, abi = some abiUnits ∧ parseAbiVersion abiUnits = some version ∧
      versionInSupportedRange version = true) ∧
      signaturesSupported (signatures.getD [asciiZero + 1]) = true := by
  constructor
  · cases abi with
    | none => simp [compatibilityDecision] at supported
    | some abiUnits =>
      cases parsed : parseAbiVersion abiUnits with
      | none => simp [compatibilityDecision, parsed] at supported
      | some version =>
        by_cases inRange : versionInSupportedRange version = true
        · exact ⟨abiUnits, version, rfl, parsed, inRange⟩
        · simp [compatibilityDecision, parsed, inRange] at supported
  · cases abi with
    | none => simp [compatibilityDecision] at supported
    | some abiUnits =>
      cases parsed : parseAbiVersion abiUnits with
      | none => simp [compatibilityDecision, parsed] at supported
      | some version =>
        by_cases inRange : versionInSupportedRange version = true
        · by_cases validSignatures : signaturesSupported (signatures.getD [asciiZero + 1]) = true
          · exact validSignatures
          · simp [compatibilityDecision, parsed, inRange, validSignatures] at supported
        · simp [compatibilityDecision, parsed, inRange] at supported

theorem supported_abi_in_closed_interval {abi signatures : Option (List Nat)}
    (supported : compatibilityDecision abi signatures = .supported) :
    ∃ abiUnits version, abi = some abiUnits ∧ parseAbiVersion abiUnits = some version ∧
      ((2 < version.major ∨ (2 = version.major ∧ 3 < version.minor) ∨
        (2 = version.major ∧ 3 = version.minor ∧ 0 ≤ version.patch)) ∧
       (version.major < 2 ∨ (version.major = 2 ∧ version.minor < 4) ∨
        (version.major = 2 ∧ version.minor = 4 ∧ version.patch ≤ 0))) := by
  obtain ⟨⟨abiUnits, version, abiEq, parsed, inRange⟩, _⟩ :=
    supported_decision_has_valid_components supported
  have rangeParts : versionLE ⟨2, 3, 0⟩ version = true ∧ versionLE version ⟨2, 4, 0⟩ = true := by
    simp [versionInSupportedRange, Bool.and_eq_true] at inRange
    exact inRange
  refine ⟨abiUnits, version, abiEq, parsed, ?_⟩
  constructor
  · simpa using (versionLE_lexicographic ⟨2, 3, 0⟩ version).mp rangeParts.1
  · simpa using (versionLE_lexicographic version ⟨2, 4, 0⟩).mp rangeParts.2

theorem signature_gate_examples :
    (compatibilityDecision (some [50, 46, 52, 46, 48]) (some [49]) == .supported) &&
    (compatibilityDecision (some [50, 46, 52, 46, 48]) (some [50]) == .supported) &&
    (compatibilityDecision (some [50, 46, 52, 46, 48]) (some [50, 44, 51]) == .supported) &&
    (compatibilityDecision (some [50, 46, 52, 46, 48]) (some [51]) == .unsupportedSignatures) &&
    (compatibilityDecision (some [50, 46, 52, 46, 48]) (some []) == .unsupportedSignatures) &&
    (compatibilityDecision (some [50, 46, 52, 46, 48]) (some [49, 44, 98, 97, 100]) == .unsupportedSignatures) := by
  decide

end ParserProofs.KlibCompatibility
