namespace ParserProofs.InlineMandatoryExpansion

/-- Host-decoded facts for one residual inline call. String interning and the
external-link lookup remain in Swift; this model receives only their boolean
comparisons. -/
structure IMEInput where
  hasKnown : Bool
  knownBodyless : Bool
  declaredExists : Bool
  declaredMatches : Bool
  externalMatches : Bool
  candidateCount : Nat
  uniqueCandidateBodyless : Bool

def imeKnownNameMatches (input : IMEInput) : Bool :=
  !input.declaredExists || input.declaredMatches || input.externalMatches

def imeUsesFallback (input : IMEInput) : Bool :=
  !input.hasKnown || (input.knownBodyless && !imeKnownNameMatches input)

def imeFallbackDecision (input : IMEInput) : Bool :=
  input.candidateCount == 1 && input.uniqueCandidateBodyless

def imeDecide (input : IMEInput) : Bool :=
  if input.hasKnown && !input.knownBodyless then
    false
  else if input.hasKnown && input.knownBodyless && imeKnownNameMatches input then
    true
  else
    imeFallbackDecision input

def imeRequired (input : IMEInput) : Bool :=
  (input.hasKnown && input.knownBodyless && imeKnownNameMatches input) ||
    (imeUsesFallback input && imeFallbackDecision input)

theorem imeDecide_eq_required (input : IMEInput) :
    imeDecide input = imeRequired input := by
  obtain ⟨hasKnown, knownBodyless, declaredExists, declaredMatches, externalMatches,
    candidateCount, uniqueCandidateBodyless⟩ := input
  cases hasKnown <;> cases knownBodyless <;> cases declaredExists <;>
    cases declaredMatches <;> cases externalMatches <;>
    simp [imeDecide, imeRequired, imeUsesFallback, imeFallbackDecision, imeKnownNameMatches]

theorem ime_known_nonbodyless_false (input : IMEInput)
    (known : input.hasKnown = true) (notBodyless : input.knownBodyless = false) :
    imeDecide input = false := by
  simp [imeDecide, known, notBodyless]

theorem ime_known_bodyless_name_match_true (input : IMEInput)
    (known : input.hasKnown = true) (bodyless : input.knownBodyless = true)
    (nameMatches : imeKnownNameMatches input = true) :
    imeDecide input = true := by
  simp [imeDecide, known, bodyless, nameMatches]

theorem ime_fallback_iff_unique_bodyless (input : IMEInput)
    (fallback : imeUsesFallback input = true) :
    imeDecide input = (input.candidateCount == 1 && input.uniqueCandidateBodyless) := by
  obtain ⟨hasKnown, knownBodyless, declaredExists, declaredMatches, externalMatches,
    candidateCount, uniqueCandidateBodyless⟩ := input
  cases hasKnown <;> cases knownBodyless <;> cases declaredExists <;>
    cases declaredMatches <;> cases externalMatches <;>
    simp [imeDecide, imeUsesFallback, imeFallbackDecision, imeKnownNameMatches] at fallback ⊢

end ParserProofs.InlineMandatoryExpansion
