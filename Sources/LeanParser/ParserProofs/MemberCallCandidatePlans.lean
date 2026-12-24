import Init.Data.List.Lemmas
import Std.Data.HashMap
import Std.Data.HashSet
import Std.Data.HashSet.Lemmas

section

/- Original module: MemberCallBinding. -/

set_option warningAsError true

namespace ParserProofs.MemberCallBinding

structure Candidate where
  symbol : UInt64
  owner : Option UInt64
  imported : Bool
  isExtension : Bool := false
  extensionArityMatches : Bool := false
  extensionSubtypeMatches : Bool := false
  extensionNominalMatches : Bool := false
  deriving DecidableEq, Repr

def bfsOwners (directSupertypes : UInt64 → List UInt64) (root : UInt64) (ownerLimit : Nat) : List UInt64 := Id.run do
  let mut queue := #[root]
  let mut cursor := 0
  let mut visitedReversed : List UInt64 := []
  let mut visited : Std.HashSet UInt64 := {}
  let mut pendingCounts : Std.HashMap UInt64 Nat := {(root, 1)}
  for _ in [0:ownerLimit] do
    if cursor >= queue.size then break
    let owner := queue[cursor]!
    cursor := cursor + 1
    pendingCounts := pendingCounts.insert owner ((pendingCounts.getD owner 0) - 1)
    if !visited.contains owner then
      visited := visited.insert owner
      visitedReversed := owner :: visitedReversed
      let next := (directSupertypes owner).filter fun supertype =>
        !visited.contains supertype && pendingCounts.getD supertype 0 == 0
      for supertype in next do
        queue := queue.push supertype
        pendingCounts := pendingCounts.insert supertype ((pendingCounts.getD supertype 0) + 1)
  return visitedReversed.reverse

def candidateBefore (left right : Candidate) : Bool :=
  if left.imported == right.imported then left.symbol ≤ right.symbol else left.imported

def extensionReceiverMatches
    (nameIsNullOrEmpty : Bool) (argumentCount : Nat) (candidate : Candidate) : Bool :=
  candidate.extensionArityMatches &&
    (candidate.extensionSubtypeMatches ||
      (argumentCount == 0 && nameIsNullOrEmpty && candidate.extensionNominalMatches))

def availableCandidates
    (owners : List UInt64) (nullableReceiver nameIsNullOrEmpty : Bool) (argumentCount : Nat)
    (candidates : List Candidate) : List Candidate :=
  let ownerSet := Std.HashSet.ofList owners
  (candidates.filter fun candidate =>
    if candidate.isExtension then
      nullableReceiver && extensionReceiverMatches nameIsNullOrEmpty argumentCount candidate
    else
      match candidate.owner with
      | some owner => ownerSet.contains owner
      | none => false).mergeSort candidateBefore

def selectFirstCompatible
    (candidates : List Candidate) (compatible : UInt64 → Bool) : Option Candidate :=
  candidates.find? fun candidate => compatible candidate.symbol

end ParserProofs.MemberCallBinding

end

section

/- Original module: RegularMemberCandidatePlan. -/

set_option warningAsError true

namespace ParserProofs.RegularMemberCandidatePlan

inductive Adjustment where
  | unchanged
  | withDefault
  | coerceIn
  deriving DecidableEq, Repr

structure CandidateFacts where
  isFunction : Bool
  isSourceBacked : Bool
  hasMutableMapReceiver : Bool
  hasFloatingRangeParameter : Bool
  deriving DecidableEq, Repr

structure Input where
  adjustment : Adjustment
  receiverIsMutableMap : Bool
  floatingPointRangeArguments : List Bool
  candidates : List Nat
  genericRangeCandidates : List Nat
  candidateFacts : List CandidateFacts
  deriving DecidableEq, Repr

def emptyFacts : CandidateFacts :=
  { isFunction := false
    isSourceBacked := false
    hasMutableMapReceiver := false
    hasFloatingRangeParameter := false }

def factsFor (input : Input) (candidate : Nat) : CandidateFacts :=
  input.candidateFacts.getD candidate emptyFacts

def isMutableMapCandidate (input : Input) (candidate : Nat) : Bool :=
  let facts := factsFor input candidate
  facts.isSourceBacked && facts.hasMutableMapReceiver

def isFloatingRangeCandidate (input : Input) (candidate : Nat) : Bool :=
  (factsFor input candidate).hasFloatingRangeParameter

def isAppendableFloatingRangeCandidate (input : Input) (candidate : Nat) : Bool :=
  let facts := factsFor input candidate
  facts.isFunction && facts.isSourceBacked && facts.hasFloatingRangeParameter

def plan (input : Input) : List Nat :=
  match input.adjustment with
  | .unchanged => input.candidates
  | .withDefault =>
    let mutableMapCandidates := input.candidates.filter (isMutableMapCandidate input)
    if input.receiverIsMutableMap && !mutableMapCandidates.isEmpty then mutableMapCandidates
    else input.candidates
  | .coerceIn =>
    if input.floatingPointRangeArguments.any id then
      let additions := input.genericRangeCandidates.filter fun candidate =>
        isAppendableFloatingRangeCandidate input candidate
          && !(input.candidates.contains candidate)
      input.candidates ++ additions
    else
      input.candidates.filter fun candidate => !isFloatingRangeCandidate input candidate

private def planFast (input : Input) : List Nat :=
  match input.adjustment with
  | .unchanged => input.candidates
  | .withDefault =>
    let mutableMapCandidates := input.candidates.filter (isMutableMapCandidate input)
    if input.receiverIsMutableMap && !mutableMapCandidates.isEmpty then mutableMapCandidates
    else input.candidates
  | .coerceIn =>
    if input.floatingPointRangeArguments.any id then
      let seen := Std.HashSet.ofList input.candidates
      let additions := input.genericRangeCandidates.filter fun candidate =>
        isAppendableFloatingRangeCandidate input candidate
          && !(seen.contains candidate)
      input.candidates ++ additions
    else
      input.candidates.filter fun candidate => !isFloatingRangeCandidate input candidate

@[csimp] private theorem plan_eq_fast : @plan = @planFast := by
  funext input
  unfold plan planFast
  cases input.adjustment with
  | unchanged => rfl
  | withDefault => rfl
  | coerceIn =>
    by_cases h : input.floatingPointRangeArguments.any id = true
    · simp only [h, ↓reduceIte]
      have hfilter :
          input.genericRangeCandidates.filter (fun candidate =>
            isAppendableFloatingRangeCandidate input candidate
              && !input.candidates.contains candidate) =
          input.genericRangeCandidates.filter (fun candidate =>
            isAppendableFloatingRangeCandidate input candidate
              && !(Std.HashSet.ofList input.candidates).contains candidate) := by
        apply List.filter_congr
        intro candidate _
        simp
      rw [hfilter]
    · simp only [h, Bool.false_eq_true, ↓reduceIte]

def readNat (words : Array UInt64) (index : Nat) : Nat :=
  ((words[index]?).getD 0).toNat

def readNatList (words : Array UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun offset => readNat words (start + offset)

def readBoolList (words : Array UInt64) (start count : Nat) : List Bool :=
  (List.range count).map fun offset => readNat words (start + offset) == 1

def readFacts (words : Array UInt64) (start count : Nat) : List CandidateFacts :=
  (List.range count).map fun offset =>
    let row := start + offset * 4
    { isFunction := readNat words row == 1
      isSourceBacked := readNat words (row + 1) == 1
      hasMutableMapReceiver := readNat words (row + 2) == 1
      hasFloatingRangeParameter := readNat words (row + 3) == 1 }

def decodeInput (words : Array UInt64) : Option Input := do
  if words.size < 6 then none else
  let adjustment ←
    match readNat words 0 with
    | 0 => some Adjustment.withDefault
    | 1 => some Adjustment.coerceIn
    | 2 => some Adjustment.unchanged
    | _ => none
  let receiverIsMutableMapWord := readNat words 1
  let argumentCount := readNat words 2
  let candidateCount := readNat words 3
  let genericCandidateCount := readNat words 4
  let factsCount := readNat words 5
  let expectedCount := 6 + argumentCount + candidateCount + genericCandidateCount + factsCount * 4
  if words.size != expectedCount || receiverIsMutableMapWord > 1 then none else
  let argumentStart := 6
  let candidateStart := argumentStart + argumentCount
  let genericCandidateStart := candidateStart + candidateCount
  let factsStart := genericCandidateStart + genericCandidateCount
  let allBooleanWordsValid :=
    (List.range argumentCount).all fun offset => readNat words (argumentStart + offset) <= 1
      && (List.range (factsCount * 4)).all fun offset => readNat words (factsStart + offset) <= 1
  if !allBooleanWordsValid then none else
  let candidates := readNatList words candidateStart candidateCount
  let genericRangeCandidates := readNatList words genericCandidateStart genericCandidateCount
  if (candidates ++ genericRangeCandidates).any fun candidate => candidate >= factsCount then none else
  some {
    adjustment := adjustment
    receiverIsMutableMap := receiverIsMutableMapWord == 1
    floatingPointRangeArguments := readBoolList words argumentStart argumentCount
    candidates := candidates
    genericRangeCandidates := genericRangeCandidates
    candidateFacts := readFacts words factsStart factsCount
  }

def planWords (words : Array UInt64) : Array UInt64 :=
  match decodeInput words with
  | none => #[]
  | some input => (plan input).toArray.map UInt64.ofNat

end ParserProofs.RegularMemberCandidatePlan

end
