import SemaProofs.MemberCallCandidatePlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.MemberCallBindingFFI

open ParserProofs.MemberCallBinding

@[extern "kswiftk_lean_member_call_binding_query"]
opaque query (context : USize) (kind : UInt8) (left right : UInt64) : UInt64

def readOwnerSupertypes (context : USize) (owner : UInt64) : List UInt64 := Id.run do
  let count := query context 1 owner 0
  let mut result := []
  for index in List.range count.toNat do
    result := query context 2 owner (UInt64.ofNat index) :: result
  return result.reverse

def readMemberCandidates (context : USize) (owner : UInt64) : List Candidate := Id.run do
  let count := query context 3 owner 0
  let mut result := []
  for index in List.range count.toNat do
    let symbol := query context 4 owner (UInt64.ofNat index)
    let imported := query context 5 symbol 0 != 0
    result := ({ symbol, owner := some owner, imported } : Candidate) :: result
  return result.reverse

def readExtensionCandidates (context : USize) : List Candidate := Id.run do
  let count := query context 6 0 0
  let mut result := []
  for index in List.range count.toNat do
    let symbol := query context 7 (UInt64.ofNat index) 0
    let flags := query context 8 (UInt64.ofNat index) 0
    let imported := query context 5 symbol 0 != 0
    result := ({
      symbol,
      owner := none,
      imported,
      isExtension := true,
      extensionArityMatches := flags &&& 1 != 0,
      extensionSubtypeMatches := flags &&& 2 != 0,
      extensionNominalMatches := flags &&& 4 != 0
    } : Candidate) :: result
  return result.reverse

def run (context : USize) (root : UInt64) (ownerLimit : UInt64) (nullableReceiver : UInt8)
    (nameIsNullOrEmpty : UInt8) (argumentCount : UInt64) : UInt64 := Id.run do
  let owners := bfsOwners (readOwnerSupertypes context) root ownerLimit.toNat
  let mut candidates := owners.flatMap (readMemberCandidates context ·)
  if nullableReceiver != 0 then
    candidates := candidates ++ readExtensionCandidates context
  let ordered := availableCandidates owners (nullableReceiver != 0) (nameIsNullOrEmpty != 0)
    argumentCount.toNat candidates
  match selectFirstCompatible ordered fun symbol => query context 9 symbol 0 != 0 with
  | some candidate => candidate.symbol
  | none => (18446744073709551615 : UInt64)

@[export kswiftk_lean_member_call_binding_compute]
def compute (context : USize) (root : UInt64) (ownerLimit : UInt64) (nullableReceiver : UInt8)
    (nameIsNullOrEmpty : UInt8) (argumentCount : UInt64) : UInt64 :=
  run context root ownerLimit nullableReceiver nameIsNullOrEmpty argumentCount

end ParserProofs.Runtime.MemberCallBindingFFI
end

section
section

/- Original module: MemberApplicabilityScope. -/

/-
Word-encoded requests for member-applicability scope selection. The first
input token is a phase tag:

0: seed — `[0, receiverCount, originalCount, originalRecords...,
           initialCount, initialRecords...]`
1: probe verdict — `[1, verdict, originalCount, original...,
                    currentCount, current..., excludedCount, excluded...]`
2: retry tier — `[2, receiverCount, nextCount, nextRecords...,
                  excludedCount, excluded...]`
3: legacy retry admission (differential reference) — `[3, excluded, kind, dslBlocked, accessible]`

Candidate records are `[symbol, flags, receiverMaskWords...]`. The mask width
is `ceil(receiverCount / 64)` words. Flag bits are regular nominal member,
scope extension, DSL blocked, visible, and admissible. Verdicts are
applicable = 0, inapplicable = 1, deferred = 2.

Selection-plan output is:
`[action, receiver, probeCount, probe..., finalCount, final...,
  excludedCount, excluded..., knownCount, known...]`
with final = 0, probe = 1, and retry-needed = 2. Admission output is a
single Boolean word. Malformed input returns `valid = 0`.
-/

namespace ParserProofs.Runtime.MemberApplicabilityScope

open ParserProofs.MemberApplicabilityScope

structure ScanInput where
  tokens : Array UInt64

structure ScanResult where
  valid : UInt64
  words : Array UInt64
  deriving DecidableEq

def flagRegular : Nat := 1
def flagScopeExtension : Nat := 2
def flagDslBlocked : Nat := 4
def flagVisible : Nat := 8
def flagAdmissible : Nat := 16

def hasBit (bits bit : Nat) : Bool :=
  bits / bit % 2 == 1

def readNats (words : List Nat) (count : Nat) : Option (List Nat × List Nat) :=
  if words.length < count then
    none
  else
    some (words.take count, words.drop count)

def parseCandidate (words : List Nat) (maskWidth : Nat) : Option (CandidateFacts × List Nat) :=
  match words with
  | symbol :: flags :: rest => do
    let (mask, remainder) ← readNats rest maskWidth
    some (⟨symbol,
      hasBit flags flagRegular,
      hasBit flags flagScopeExtension,
      hasBit flags flagDslBlocked,
      hasBit flags flagVisible,
      hasBit flags flagAdmissible,
      mask⟩, remainder)
  | _ => none

def parseCandidates (words : List Nat) (maskWidth : Nat) : Nat → Option (List CandidateFacts × List Nat)
  | 0 => some ([], words)
  | count + 1 => do
    let (candidate, rest) ← parseCandidate words maskWidth
    let (candidates, remainder) ← parseCandidates rest maskWidth count
    pure (candidate :: candidates, remainder)

def parseSymbolSection (words : List Nat) : Option (List Nat × List Nat) :=
  match words with
  | count :: rest => readNats rest count
  | _ => none

def parseSeedInput (words : List Nat) : Option (Nat × List CandidateFacts × List CandidateFacts) := do
  match words with
  | receiverCount :: originalCount :: rest =>
    let maskWidth := (receiverCount + 63) / 64
    let (original, afterOriginal) ← parseCandidates rest maskWidth originalCount
    match afterOriginal with
    | initialCount :: afterInitialCount =>
      let (initial, remainder) ← parseCandidates afterInitialCount maskWidth initialCount
      match remainder with
      | [] => pure (receiverCount, original, initial)
      | _ => none
    | _ => none
  | _ => none

def parseAfterInput (words : List Nat) : Option (Applicability × ProbeState) := do
  match words with
  | verdictWord :: rest =>
    let verdict ←
      match verdictWord with
      | 0 => some Applicability.applicable
      | 1 => some Applicability.inapplicable
      | 2 => some Applicability.deferred
      | _ => none
    let (original, afterOriginal) ← parseSymbolSection rest
    let (current, afterCurrent) ← parseSymbolSection afterOriginal
    let (excluded, remainder) ← parseSymbolSection afterCurrent
    match remainder with
    | [] => pure (verdict, ⟨original, current, excluded⟩)
    | _ => none
  | _ => none

def parseRetryInput (words : List Nat) : Option (Nat × List CandidateFacts × List Nat) := do
  match words with
  | receiverCount :: nextCount :: rest =>
    let maskWidth := (receiverCount + 63) / 64
    let (next, afterNext) ← parseCandidates rest maskWidth nextCount
    let (excluded, remainder) ← parseSymbolSection afterNext
    match remainder with
    | [] => pure (receiverCount, next, excluded)
    | _ => none
  | _ => none

def actionCode : PlanAction → Nat
  | .final => 0
  | .probe => 1
  | .retryNeeded => 2

def encodeSection (values : List Nat) : List Nat :=
  values.length :: values

def encodePlan (plan : SelectionPlan) : List Nat :=
  [actionCode plan.action, plan.receiver] ++
    encodeSection plan.probe ++
    encodeSection plan.final ++
    encodeSection plan.excluded ++
    encodeSection plan.known

def encodeWords (words : List Nat) : Array UInt64 :=
  (words.map UInt64.ofNat).toArray

-- @describe word ParserProofs.Runtime.MemberApplicabilityScope.run
def run (input : ScanInput) : ScanResult :=
  let tokens := input.tokens.toList.map UInt64.toNat
  let output? : Option (List Nat) :=
    match tokens with
    | 0 :: rest =>
      (parseSeedInput rest).map fun input =>
        encodePlan (seedPlan input.1 input.2.1 input.2.2)
    | 1 :: rest =>
      (parseAfterInput rest).map fun input =>
        encodePlan (afterProbePlan input.1 input.2)
    | 2 :: rest =>
      (parseRetryInput rest).map fun input =>
        encodePlan (retryPlan input.1 input.2.1 input.2.2)
    | [3, excluded, kind, dslBlocked, accessible] =>
      some [if retryAdmission excluded kind dslBlocked accessible then 1 else 0]
    | _ => none
  match output? with
  | some words => ⟨1, encodeWords words⟩
  | none => ⟨0, #[]⟩

end ParserProofs.Runtime.MemberApplicabilityScope

namespace ParserProofs.Runtime.MemberApplicabilityRetryAdmission

structure Input where
  excluded : UInt8
  kind : UInt8
  dslBlocked : UInt8
  accessible : UInt8

structure Result where
  admitted : UInt8

-- @describe scalar ParserProofs.Runtime.MemberApplicabilityRetryAdmission.run
def run (input : Input) : Result :=
  ⟨if ParserProofs.MemberApplicabilityScope.retryAdmission
      input.excluded.toNat input.kind.toNat input.dslBlocked.toNat input.accessible.toNat
    then 1 else 0⟩

end ParserProofs.Runtime.MemberApplicabilityRetryAdmission

end

section

/- Original module: RegularMemberCandidatePlan. -/

namespace ParserProofs.Runtime.RegularMemberCandidatePlan

open ParserProofs.RegularMemberCandidatePlan

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  candidateIndices : Array UInt64

-- @describe word ParserProofs.Runtime.RegularMemberCandidatePlan.run
def run (input : ScanInput) : ScanResult :=
  ⟨planWords input.words⟩

end ParserProofs.Runtime.RegularMemberCandidatePlan

end
end
