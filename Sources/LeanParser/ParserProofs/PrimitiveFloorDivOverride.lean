set_option warningAsError true

/-!
# Primitive `floorDiv` user-extension override policy

This module models the pure decision made by
`CallTypeChecker.hasUserFloorDivExtension`. The Swift host owns symbol-table
lookup, visibility checking, call-shape applicability, source-manager origins,
and interned names. Each candidate is transported as one typed word ABI row;
Lean owns only the ordering and the user/stdlib classification policy.
-/

namespace ParserProofs.PrimitiveFloorDivOverride

/-- Facts collected by the host for one extension candidate. -/
structure CandidateFacts where
  symbolFound : Bool
  accessible : Bool
  callShapeMatches : Bool
  originKnown : Bool
  originIsUser : Bool
  fqNameFirstIsKotlin : Bool
  deriving DecidableEq, Repr

def symbolFoundMask : UInt64 := 1
def accessibleMask : UInt64 := 2
def callShapeMatchesMask : UInt64 := 4
def originKnownMask : UInt64 := 8
def originIsUserMask : UInt64 := 16
def fqNameFirstIsKotlinMask : UInt64 := 32

private def bit (enabled : Bool) (mask : UInt64) : UInt64 :=
  if enabled then mask else 0

/-- Encode one candidate in the stable word layout shared with the Swift host. -/
def encodeCandidate (facts : CandidateFacts) : UInt64 :=
  bit facts.symbolFound symbolFoundMask |||
    bit facts.accessible accessibleMask |||
    bit facts.callShapeMatches callShapeMatchesMask |||
    bit facts.originKnown originKnownMask |||
    bit facts.originIsUser originIsUserMask |||
    bit facts.fqNameFirstIsKotlin fqNameFirstIsKotlinMask

private def hasBit (word mask : UInt64) : Bool :=
  word &&& mask != 0

/-- Decode one candidate word. Bits outside the defined mask are reserved and
ignored so newer hosts can reject old words without changing row width. -/
def decodeCandidate (word : UInt64) : CandidateFacts := {
  symbolFound := hasBit word symbolFoundMask
  accessible := hasBit word accessibleMask
  callShapeMatches := hasBit word callShapeMatchesMask
  originKnown := hasBit word originKnownMask
  originIsUser := hasBit word originIsUserMask
  fqNameFirstIsKotlin := hasBit word fqNameFirstIsKotlinMask
}

/-- A candidate can shadow the primitive builtin only when the symbol exists,
is visible at the use site, and has an applicable call shape. -/
def isApplicable (facts : CandidateFacts) : Bool :=
  facts.symbolFound && facts.accessible && facts.callShapeMatches

/-- Source-manager origin is authoritative when available. When it is absent,
the fallback treats declarations outside the root `kotlin` package as user
code, matching the production recovery path for symbols without a source file. -/
def candidateFactsIsUser (facts : CandidateFacts) : Bool :=
  if isApplicable facts then
    if facts.originKnown then
      facts.originIsUser
    else
      !facts.fqNameFirstIsKotlin
  else
    false

/-- Scan candidate words in priority order. The first applicable user
extension is decisive; later candidates are not decoded after that success. -/
def scanCandidateWords : List UInt64 → Bool
  | [] => false
  | word :: rest =>
      if candidateFactsIsUser (decodeCandidate word) then
        true
      else
        scanCandidateWords rest

def scanWords (words : Array UInt64) : Bool :=
  scanCandidateWords words.toList

/-- Non-primitive receivers never enter the primitive `floorDiv` override. -/
def hasUserExtension (receiverIsPrimitive : Bool) (words : Array UInt64) : Bool :=
  if receiverIsPrimitive then
    scanWords words
  else
    false

theorem non_primitive_receiver_never_overrides (words : Array UInt64) :
    hasUserExtension false words = false := by
  simp [hasUserExtension]

theorem empty_candidate_scan_has_no_user_extension :
    scanCandidateWords [] = false := rfl

theorem missing_symbol_is_not_user (facts : CandidateFacts)
    (hsymbol : facts.symbolFound = false) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, isApplicable, hsymbol]

theorem inaccessible_candidate_is_not_user (facts : CandidateFacts)
    (haccessible : facts.accessible = false) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, isApplicable, haccessible]

theorem inapplicable_call_shape_is_not_user (facts : CandidateFacts)
    (hshape : facts.callShapeMatches = false) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, isApplicable, hshape]

theorem known_user_origin_is_decisive (facts : CandidateFacts)
    (happlicable : isApplicable facts = true)
    (hknown : facts.originKnown = true) (huser : facts.originIsUser = true) :
    candidateFactsIsUser facts = true := by
  simp [candidateFactsIsUser, happlicable, hknown, huser]

theorem known_non_user_origin_is_decisive (facts : CandidateFacts)
    (happlicable : isApplicable facts = true)
    (hknown : facts.originKnown = true) (huser : facts.originIsUser = false) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, happlicable, hknown, huser]

theorem unknown_origin_non_kotlin_falls_back_to_user (facts : CandidateFacts)
    (happlicable : isApplicable facts = true)
    (hknown : facts.originKnown = false) (hkotlin : facts.fqNameFirstIsKotlin = false) :
    candidateFactsIsUser facts = true := by
  simp [candidateFactsIsUser, happlicable, hknown, hkotlin]

theorem unknown_origin_kotlin_falls_back_to_stdlib (facts : CandidateFacts)
    (happlicable : isApplicable facts = true)
    (hknown : facts.originKnown = false) (hkotlin : facts.fqNameFirstIsKotlin = true) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, happlicable, hknown, hkotlin]

theorem scan_stops_at_first_success (word : UInt64) (tail : List UInt64)
    (huser : candidateFactsIsUser (decodeCandidate word) = true) :
    scanCandidateWords (word :: tail) = true := by
  simp [scanCandidateWords, huser]

theorem scan_skips_rejected_candidate (word : UInt64) (tail : List UInt64)
    (huser : candidateFactsIsUser (decodeCandidate word) = false) :
    scanCandidateWords (word :: tail) = scanCandidateWords tail := by
  simp [scanCandidateWords, huser]

end ParserProofs.PrimitiveFloorDivOverride
