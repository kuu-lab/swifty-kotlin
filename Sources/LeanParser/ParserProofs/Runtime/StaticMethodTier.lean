import ParserProofs.StaticMethodTier

set_option warningAsError true

/-!
Word transport for static-method tier selection. The fixed `phase` input
selects the operation:

* phase 0 — candidate filtering and lookup-tier fallback. Tokens are
  `[tier, owner, count, candidateRecords...]`, where tier is qualified = 0 or
  short-name = 1 and each fixed-width record is
  `[symbolPresent, isFunction, parentPresent, parent, hasSignature,
    receiverTypeAbsent]`.
* phase 1 — visibility ordering. Tokens are `[count, outcomes...]`, with
  elided = 0, visible = 1, and invisible = 2.

A malformed request returns `valid = 0`. Valid candidate output is one of
`[1, count, indices...]` (use this ordered tier), `[2]` (perform the lazy
short-name lookup), or `[3]` (no static candidates). Valid visibility output
is one of `[0]` (fall through), `[1, index]` (diagnose this invisible
candidate), or `[2, count, indices...]` (resolve this ordered visible tier).
-/

namespace ParserProofs.Runtime.StaticMethodTier

open ParserProofs.StaticMethodTier

structure ScanInput where
  tokens : Array UInt64
  phase : UInt64

structure ScanResult where
  valid : UInt64
  words : Array UInt64

private def decodeTier : UInt64 → Option LookupTier
  | 0 => some .qualified
  | 1 => some .shortName
  | _ => none

private def decodeOutcome : UInt64 → Option VisibilityOutcome
  | 0 => some .elided
  | 1 => some .visible
  | 2 => some .invisible
  | _ => none

private def parseCandidates : Nat → List UInt64 → Option (List CandidateFacts × List UInt64)
  | 0, rest => some ([], rest)
  | count + 1, symbolPresent :: isFunction :: parentPresent :: parent :: hasSignature :: receiverTypeAbsent :: rest =>
    match parseCandidates count rest with
    | none => none
    | some (candidates, remaining) =>
      some (({
        symbolPresent := symbolPresent != 0
        isFunction := isFunction != 0
        parent := if parentPresent != 0 then some parent.toNat else none
        hasSignature := hasSignature != 0
        receiverTypeAbsent := receiverTypeAbsent != 0
      } : CandidateFacts) :: candidates, remaining)
  | _ + 1, _ => none

private def decodeCandidateRequest (words : Array UInt64) :
    Option (LookupTier × Nat × List CandidateFacts) :=
  match words.toList with
  | tierWord :: ownerWord :: countWord :: rest =>
    match decodeTier tierWord with
    | none => none
    | some tier =>
      match parseCandidates countWord.toNat rest with
      | none => none
      | some (candidates, remaining) =>
        if remaining.isEmpty then
          some (tier, ownerWord.toNat, candidates)
        else
          none
  | _ => none

private def decodeOutcomes : List UInt64 → Option (List VisibilityOutcome)
  | [] => some []
  | word :: rest =>
    match decodeOutcome word with
    | none => none
    | some outcome =>
      match decodeOutcomes rest with
      | none => none
      | some outcomes => some (outcome :: outcomes)

private def decodeVisibilityRequest (words : Array UInt64) : Option (List VisibilityOutcome) :=
  match words.toList with
  | countWord :: rest =>
    if countWord.toNat != rest.length then
      none
    else
      decodeOutcomes rest
  | _ => none

private def encodeCandidatePlan : CandidatePlan → Array UInt64
  | .candidates indices =>
    ([(1 : UInt64), UInt64.ofNat indices.length] ++ indices.map UInt64.ofNat).toArray
  | .shortNameFallback => #[2]
  | .noCandidates => #[3]

private def encodeVisibilityPlan : VisibilityPlan → Array UInt64
  | .fallthrough => #[0]
  | .diagnoseInvisible index => #[1, UInt64.ofNat index]
  | .resolveVisible indices =>
    ([(2 : UInt64), UInt64.ofNat indices.length] ++ indices.map UInt64.ofNat).toArray

-- @describe word
def run (input : ScanInput) : ScanResult :=
  if input.phase == 0 then
    match decodeCandidateRequest input.tokens with
    | some (tier, owner, candidates) =>
      ⟨1, encodeCandidatePlan (ParserProofs.StaticMethodTier.candidatePlan tier owner candidates)⟩
    | none => ⟨0, #[]⟩
  else if input.phase == 1 then
    match decodeVisibilityRequest input.tokens with
    | some outcomes =>
      ⟨1, encodeVisibilityPlan (ParserProofs.StaticMethodTier.visibilityPlan outcomes)⟩
    | none => ⟨0, #[]⟩
  else
    ⟨0, #[]⟩

end ParserProofs.Runtime.StaticMethodTier
