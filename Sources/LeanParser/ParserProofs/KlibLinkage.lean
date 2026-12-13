import Init.Omega
import ParserProofs.NominalLayoutOrder
import ParserProofs.OverrideDefaultProvider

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

private def parsePatch (allowsSuffix : Bool) (units : List Nat) : Option Nat :=
  if allowsSuffix then
    let (digits, suffix) := units.span isAsciiDigit
    match suffix with
    | [] | 43 :: _ | 45 :: _ => parseDecimal digits
    | _ => none
  else
    parseDecimal units

private def parseVersionParts
    (allowsSuffix : Bool) (majorUnits minorUnits patchUnits : List Nat) : Option Version := do
  let major ← parseDecimal majorUnits
  let minor ← parseDecimal minorUnits
  let patch ← parsePatch allowsSuffix patchUnits
  return ⟨major, minor, patch⟩

def parseVersion (allowsSuffix : Bool) (units : List Nat) : Option Version :=
  match splitDots units with
  | [major, minor] => parseVersionParts allowsSuffix major minor [asciiZero]
  | [major, minor, patch] => parseVersionParts allowsSuffix major minor patch
  | _ => none

def parseAbiVersion (units : List Nat) : Option Version :=
  parseVersion false units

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

namespace ParserProofs.KlibDefaultInheritance

structure Signature where
  arity : Nat
  flagCount : Nat
  hasDefault : Bool
  knownOwner : Option Nat
  deriving Inhabited

def select (candidates : Array (List Nat)) (signatures : Array (Option Signature))
    (root : Nat) : Option (Nat × Signature) := do
  let target ← signatures[root]?.join
  let hasDefault := fun id => ((signatures[id]?.join).map (·.hasDefault)).getD false
  let bases := fun id => candidates.getD id []
  let provider ← resolveDefaultProvider bases hasDefault (fun id => !(bases id).isEmpty)
    signatures.size root
  let providerSignature ← signatures[provider]?.join
  let owner := providerSignature.knownOwner.getD provider
  let source ← signatures[owner]?.join
  if source.flagCount = target.arity then
    some (owner, { target with flagCount := source.flagCount, hasDefault := source.hasDefault,
                               knownOwner := some owner })
  else
    none

def plan (candidates : Array (List Nat)) (initial : Array (Option Signature))
    (roots : Array Nat) : Array (Option Nat) := Id.run do
  let mut signatures := initial
  let mut owners := Array.emptyWithCapacity roots.size
  for root in roots do
    if let some (owner, signature) := select candidates signatures root then
      signatures := signatures.setIfInBounds root (some signature)
      owners := owners.push (some owner)
    else
      owners := owners.push none
  return owners

theorem select_preserves_direct_defaults
    (candidates : Array (List Nat)) (signatures : Array (Option Signature))
    (root : Nat) (target : Signature)
    (found : signatures[root]?.join = some target) (direct : target.hasDefault = true) :
    select candidates signatures root = none := by
  simp only [select, Option.bind_eq_bind, found, Option.bind_some, resolveDefaultProvider,
    Option.map, Option.getD, direct, ite_true, Option.bind_none]

theorem select_applies_matching_arity
    (candidates : Array (List Nat)) (signatures : Array (Option Signature))
    (root owner : Nat) (updated : Signature)
    (hit : select candidates signatures root = some (owner, updated)) :
    ∃ source, signatures[owner]?.join = some source ∧ source.flagCount = updated.arity := by
  simp only [select, Option.bind_eq_bind, Option.bind_eq_some_iff] at hit
  obtain ⟨target, _, provider, _, providerSignature, _, source, found, applied⟩ := hit
  split at applied
  next matched =>
    simp only [Option.some.injEq, Prod.mk.injEq] at applied
    rcases applied with ⟨rfl, rfl⟩
    exact ⟨source, found, matched⟩
  next => contradiction

end ParserProofs.KlibDefaultInheritance

namespace ParserProofs.KlibDependencyOrder

structure Module where
  name : Nat
  dependencies : Array Nat
  deriving Inhabited

def plan (modules : Array Module) (emptyName : Nat) (implicitStdlib : Option Nat) : List Nat := Id.run do
  let mut firstByName : Std.HashMap Nat Nat := {}
  let mut roots := #[]
  for i in [:modules.size] do
    let name := modules[i]!.name
    if !firstByName.contains name then
      firstByName := firstByName.insert name i
      roots := roots.push i

  let mut graph : Array (List Nat) := #[]
  let mut edge := modules.size
  for module in modules do
    let mut children := []
    for dependency in module.dependencies do
      if dependency != emptyName then
        match firstByName[dependency]? with
        | some target => children := target :: children
        | none =>
          -- Each missing edge has its own leaf so postorder preserves warning order and repeats.
          if some dependency != implicitStdlib then
            children := edge :: children
      edge := edge + 1
    graph := graph.push children.reverse

  return (NominalLayoutOrder.plan (fun node => graph[node]?.getD []) roots.toList edge edge).order

end ParserProofs.KlibDependencyOrder

namespace ParserProofs.KlibExternalConstructor

inductive ArgumentStorage where
  | current
  | pre240
  | regular
  deriving DecidableEq

def argumentStorage (hasCurrent hasPre240 : Bool) : ArgumentStorage :=
  if hasCurrent then .current else if hasPre240 then .pre240 else .regular

inductive Compatibility where
  | unknown
  | subtype
  | mismatch
  deriving DecidableEq

def applicable (argumentCount : Nat) (parameterCount : Option Nat)
    (compatibility : Nat → Compatibility) : Bool :=
  parameterCount == some argumentCount &&
    (List.range argumentCount).all fun index => compatibility index != .mismatch

def selectUnique (candidateCount : Nat) (isApplicable : Nat → Bool) : Option Nat :=
  match (List.range candidateCount).filter isApplicable with
  | [index] => some index
  | _ => none

theorem current_precedes_pre240 (hasPre240 : Bool) :
    argumentStorage true hasPre240 = .current := rfl

theorem pre240_precedes_regular : argumentStorage false true = .pre240 := rfl

theorem regular_when_others_empty : argumentStorage false false = .regular := rfl

theorem applicable_iff (argumentCount : Nat) (parameterCount : Option Nat)
    (compatibility : Nat → Compatibility) :
    applicable argumentCount parameterCount compatibility = true ↔
      parameterCount = some argumentCount ∧
        ∀ index < argumentCount, compatibility index ≠ .mismatch := by
  simp [applicable, List.all_eq_true]

theorem selectUnique_iff (candidateCount index : Nat) (isApplicable : Nat → Bool) :
    selectUnique candidateCount isApplicable = some index ↔
      (List.range candidateCount).filter isApplicable = [index] := by
  unfold selectUnique
  cases (List.range candidateCount).filter isApplicable with
  | nil => simp
  | cons first rest => cases rest <;> simp

end ParserProofs.KlibExternalConstructor
