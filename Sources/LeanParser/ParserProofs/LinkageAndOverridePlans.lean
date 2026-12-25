import Std.Data.HashSet.Basic
import Init.Omega
import ParserProofs.NominalLayoutOrder

section

section

namespace ParserProofs

def scanOverrideCandidates
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (inProgress : List Nat) (fuel : Nat) (candidates : List Nat) : Option Nat :=
  match fuel, candidates with
  | 0, _ => none
  | _, [] => none
  | fuel' + 1, candidate :: rest =>
    if hasDefault candidate then
      some candidate
    else if isOverride candidate && !inProgress.contains candidate then
      match scanOverrideCandidates candOf hasDefault isOverride (candidate :: inProgress) fuel' (candOf candidate) with
      | some hit => some hit
      | none => scanOverrideCandidates candOf hasDefault isOverride inProgress (fuel' + 1) rest
    else
      scanOverrideCandidates candOf hasDefault isOverride inProgress (fuel' + 1) rest
  termination_by (fuel, candidates)

private def scanOverrideCandidatesFastGo
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (inProgress : Std.HashSet Nat) (fuel : Nat) (candidates : List Nat) : Option Nat :=
  match fuel, candidates with
  | 0, _ => none
  | _, [] => none
  | fuel' + 1, candidate :: rest =>
    if hasDefault candidate then
      some candidate
    else if isOverride candidate && !inProgress.contains candidate then
      match scanOverrideCandidatesFastGo candOf hasDefault isOverride (inProgress.insert candidate) fuel' (candOf candidate) with
      | some hit => some hit
      | none => scanOverrideCandidatesFastGo candOf hasDefault isOverride inProgress (fuel' + 1) rest
    else
      scanOverrideCandidatesFastGo candOf hasDefault isOverride inProgress (fuel' + 1) rest
  termination_by (fuel, candidates)

private def scanOverrideCandidatesFast
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (inProgress : List Nat) (fuel : Nat) (candidates : List Nat) : Option Nat :=
  scanOverrideCandidatesFastGo candOf hasDefault isOverride (Std.HashSet.ofList inProgress) fuel candidates

private theorem scanOverrideCandidatesFastGo_eq
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (inProgress : List Nat) (fuel : Nat) (candidates : List Nat) :
    ∀ (set : Std.HashSet Nat),
      (∀ k, set.contains k = inProgress.contains k) →
      scanOverrideCandidatesFastGo candOf hasDefault isOverride set fuel candidates =
        scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates := by
  fun_induction scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates with
  | case1 => intro set _; simp [scanOverrideCandidatesFastGo]
  | case2 => intro set _; simp [scanOverrideCandidatesFastGo]
  | case3 _ candidate _ _ hd =>
    intro set _
    simp [scanOverrideCandidatesFastGo, hd]
  | case4 inProgress fuel' candidate rest hd hov hit hhit ih1 =>
    intro set hset
    simp only [scanOverrideCandidatesFastGo, hd, Bool.false_eq_true, ↓reduceIte,
      hset candidate, hov]
    have hset' : ∀ k, (set.insert candidate).contains k = (candidate :: inProgress).contains k := by
      intro k
      by_cases hk : k = candidate <;> simp [hk, Ne.symm, hset k]
    rw [ih1 _ hset', hhit]
  | case5 inProgress fuel' candidate rest hd hov hmiss ih1 ih2 =>
    intro set hset
    simp only [scanOverrideCandidatesFastGo, hd, Bool.false_eq_true, ↓reduceIte,
      hset candidate, hov]
    have hset' : ∀ k, (set.insert candidate).contains k = (candidate :: inProgress).contains k := by
      intro k
      by_cases hk : k = candidate <;> simp [hk, Ne.symm, hset k]
    rw [ih1 _ hset', hmiss]
    exact ih2 _ hset
  | case6 _ fuel' candidate rest hd hskip ih =>
    intro set hset
    simp only [scanOverrideCandidatesFastGo, hd, Bool.false_eq_true, ↓reduceIte,
      hset candidate, hskip]
    exact ih _ hset

@[csimp] private theorem scanOverrideCandidates_eq_fast :
    @scanOverrideCandidates = @scanOverrideCandidatesFast := by
  funext candOf hasDefault isOverride inProgress fuel candidates
  symm
  exact scanOverrideCandidatesFastGo_eq candOf hasDefault isOverride inProgress fuel candidates
    (Std.HashSet.ofList inProgress) (by simp)

def resolveDefaultProvider
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (nodeCount root : Nat) : Option Nat :=
  if hasDefault root then
    none
  else
    scanOverrideCandidates candOf hasDefault isOverride [root] (nodeCount + 1) (candOf root)

theorem scan_override_hit_has_default
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool) :
    ∀ (inProgress : List Nat) (fuel : Nat) (candidates : List Nat) (hit : Nat),
    scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates = some hit →
    hasDefault hit = true := by
  intro inProgress fuel candidates
  fun_induction scanOverrideCandidates candOf hasDefault isOverride inProgress fuel candidates <;>
    grind

theorem resolve_provider_has_default
    (candOf : Nat → List Nat) (hasDefault isOverride : Nat → Bool)
    (nodeCount root hit : Nat)
    (h : resolveDefaultProvider candOf hasDefault isOverride nodeCount root = some hit) :
    hasDefault hit = true := by
  grind [resolveDefaultProvider, scan_override_hit_has_default]

end ParserProofs

end

section

namespace ParserProofs.NearestOverrideCandidates

@[specialize] def collectWith [Monad m]
    (parents localMatchesAt : UInt32 → m (Array UInt32)) (owner : UInt32) : m (Array UInt32) := do
  let mut visited : Std.HashSet UInt32 := ({} : Std.HashSet UInt32).insert owner
  let mut pending := (← parents owner).toList
  let mut candidates := #[]
  repeat
    let current :: siblings := pending | break
    pending := siblings
    unless visited.contains current do
      visited := visited.insert current
      let localMatches ← localMatchesAt current
      if localMatches.isEmpty then
        pending := (← parents current).toList ++ siblings
      else
        candidates := candidates ++ localMatches
  return candidates

end ParserProofs.NearestOverrideCandidates

end

section

/-! Method signature matching for overrides: generic bounds and dispatch slots. -/

-- KUU-4905: order-independent matching of method type-parameter upper-bound
-- sets. Two bound sets match when each bound on either side has an
-- equivalent counterpart on the other side; the comparison is symmetric and
-- insensitive to duplicates and declaration order.

namespace ParserProofs

/-- One-directional containment: every element of `l` has an `eq`-matching
    element in `r`. -/
def containment (eq : Nat → Nat → Bool) (l r : List Nat) : Bool :=
  l.all (fun b => r.any (fun b' => eq b b'))

/-- Two bound sets match under mutual containment. The reversed-direction
    containment applies `eq` with the right-side bound first, mirroring the
    Swift implementation's argument order exactly. -/
def boundsMatch (eq : Nat → Nat → Bool) (l r : List Nat) : Bool :=
  containment eq l r && containment eq r l

/-- Per-binder matching across binder lists of equal length. -/
def setsMatch (eq : Nat → Nat → Bool) (source target : List (List Nat)) : Bool :=
  source.length == target.length &&
    (source.zip target).all (fun pair => boundsMatch eq pair.1 pair.2)

/-- The matching is symmetric in the two sides, regardless of the oracle. -/
theorem boundsMatch_symmetric (eq : Nat → Nat → Bool) (l r : List Nat) :
    boundsMatch eq l r = boundsMatch eq r l := by
  simp only [boundsMatch]
  cases containment eq l r <;> cases containment eq r l <;> rfl

/-- With a reflexive oracle every set matches itself. -/
theorem boundsMatch_refl (eq : Nat → Nat → Bool) (hrefl : ∀ a, eq a a = true) (l : List Nat) :
    boundsMatch eq l l = true := by
  have key : ∀ lst : List Nat, containment eq lst lst = true := by
    intro lst
    induction lst with
    | nil => rfl
    | cons x rest ih =>
        simp only [containment, List.all_cons]
        rw [Bool.and_eq_true]
        constructor
        · simp only [List.any_cons, hrefl x, Bool.true_or]
        · simp only [containment, List.all_eq_true] at ih ⊢
          intro b hb
          have h1 := ih b hb
          simp only [List.any_cons]
          rw [h1]
          exact Bool.or_true _
  simp [boundsMatch, key]

/-- A bound set of matching binders matches itself under a reflexive oracle. -/
theorem setsMatch_refl (eq : Nat → Nat → Bool) (hrefl : ∀ a, eq a a = true) (sets : List (List Nat)) :
    setsMatch eq sets sets = true := by
  induction sets with
  | nil => rfl
  | cons hd tl ih =>
      show ((List.length (hd :: tl) == List.length (hd :: tl)) &&
        (List.zip (hd :: tl) (hd :: tl)).all (fun pair => boundsMatch eq pair.1 pair.2)) = true
      rw [beq_self_eq_true, List.zip_cons_cons, List.all_cons, Bool.true_and]
      rw [boundsMatch_refl eq hrefl hd, Bool.true_and]
      have : (List.zip tl tl).all (fun pair => boundsMatch eq pair.1 pair.2) = true := by
        have h2 := ih
        simp only [setsMatch, beq_self_eq_true, Bool.true_and] at h2
        exact h2
      exact this

/-- Duplicating the head of a bound list does not change containment:
    duplicates are irrelevant to the comparison. -/
theorem containment_dup_head (eq : Nat → Nat → Bool) (x : Nat) (l r : List Nat) :
    containment eq (x :: x :: l) r = containment eq (x :: l) r := by
  simp [containment, List.all_cons]

end ParserProofs

namespace ParserProofs.VtableOverrideMatching

structure Candidate where
  slot : UInt64
  parameters : List UInt64

def parametersMatch : List UInt64 → List UInt64 → Bool
  | [], [] => true
  | candidate :: candidates, target :: targets =>
      (candidate == 0 || candidate == target) && parametersMatch candidates targets
  | _, _ => false

def uniqueSlot : List UInt64 → Option UInt64
  | [] => none
  | first :: rest => if rest.all (· == first) then some first else none

def selectSlot (preferSoleCandidate : Bool) (target : List UInt64)
    (candidates : List Candidate) : Option UInt64 :=
  match preferSoleCandidate, candidates with
  | true, [candidate] => some candidate.slot
  | _, _ =>
      uniqueSlot ((candidates.filter (fun candidate => parametersMatch candidate.parameters target)).map Candidate.slot)

theorem parametersMatch_same_arity {candidate target : List UInt64}
    (matched : parametersMatch candidate target = true) : candidate.length = target.length := by
  induction candidate generalizing target with
  | nil => cases target <;> simp_all [parametersMatch]
  | cons first rest ih =>
    cases target with
    | nil => simp [parametersMatch] at matched
    | cons targetFirst targetRest =>
      simp only [parametersMatch, Bool.and_eq_true] at matched
      simp [ih matched.2]

theorem selectSlot_prefers_sole_candidate (target : List UInt64) (candidate : Candidate) :
    selectSlot true target [candidate] = some candidate.slot := rfl

theorem selectSlot_strict_single_candidate (target : List UInt64) (candidate : Candidate) :
    selectSlot false target [candidate] =
      if parametersMatch candidate.parameters target then some candidate.slot else none := by
  cases matched : parametersMatch candidate.parameters target <;>
    simp [selectSlot, uniqueSlot, matched]

theorem uniqueSlot_eq_some_iff (slots : List UInt64) (slot : UInt64) :
    uniqueSlot slots = some slot ↔ slots ≠ [] ∧ ∀ other ∈ slots, other = slot := by
  cases slots with
  | nil => simp [uniqueSlot]
  | cons first rest =>
    simp only [uniqueSlot, List.mem_cons, forall_eq_or_imp, List.all_eq_true, beq_iff_eq]
    constructor
    · intro selected
      split at selected
      · rename_i all
        cases selected
        exact ⟨List.cons_ne_nil _ _, rfl, all⟩
      · contradiction
    · rintro ⟨_, rfl, all⟩
      simpa using all

end ParserProofs.VtableOverrideMatching

end

end

section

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

end
