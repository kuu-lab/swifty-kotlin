import Std.Data.HashSet
import Init.Data.List.Find

section

/- Original module: ConstructorResolutionPlans. -/

/-! Ordinary class constructor candidates, conflicts, and superclass selection. -/

section
namespace ParserProofs.ClassConstructorCandidates

structure ExistingCandidate where
  signature : Option UInt64
  otherClassConstructor : Bool
  hidden : Bool
  lowPriority : Bool
  companionInvoke : Bool
  deriving Inhabited

private abbrev Signatures := Std.HashSet UInt64

def keepExisting (constructorSignatures : Signatures) (candidate : ExistingCandidate) : Bool :=
  candidate.otherClassConstructor || !candidate.hidden ||
    !(candidate.signature.any constructorSignatures.contains)

def canSuppressConstructor (candidate : ExistingCandidate) : Bool :=
  !candidate.otherClassConstructor && !candidate.lowPriority && !candidate.companionInvoke

def keepConstructor (blockingSignatures : Signatures) (signature : Option UInt64) : Bool :=
  !(signature.any blockingSignatures.contains)

def select (existing : Array ExistingCandidate) (constructors : Array (Option UInt64)) :
    Array Nat × Array Nat := Id.run do
  let constructorSignatures : Signatures := constructors.foldl (init := {}) fun keys signature =>
    signature.elim keys keys.insert
  let mut retained := #[]
  let mut blockingSignatures : Signatures := {}
  for i in [:existing.size] do
    let candidate := existing[i]!
    if keepExisting constructorSignatures candidate then
      retained := retained.push i
      if canSuppressConstructor candidate then
        if let some signature := candidate.signature then
          blockingSignatures := blockingSignatures.insert signature
  let mut appended := #[]
  for i in [:constructors.size] do
    if keepConstructor blockingSignatures constructors[i]! then
      appended := appended.push i
  return (retained, appended)

def keepOuterFallback (hasViableInherited : Bool) (outerCandidate : Bool) : Bool :=
  !(hasViableInherited && outerCandidate)

theorem otherClassConstructor_isRetained (signatures : Signatures) (candidate : ExistingCandidate)
    (foreign : candidate.otherClassConstructor = true) :
    keepExisting signatures candidate = true := by
  simp [keepExisting, foreign]

theorem missingSignature_isRetained (signatures : Signatures) :
    keepConstructor signatures none = true := rfl

theorem lowPriority_cannotSuppress (candidate : ExistingCandidate)
    (low : candidate.lowPriority = true) : canSuppressConstructor candidate = false := by
  simp [canSuppressConstructor, low]

theorem companionInvoke_cannotSuppress (candidate : ExistingCandidate)
    (invoke : candidate.companionInvoke = true) : canSuppressConstructor candidate = false := by
  simp [canSuppressConstructor, invoke]

theorem outerFallback_withoutViableInherited (outerCandidate : Bool) :
    keepOuterFallback false outerCandidate = true := rfl

end ParserProofs.ClassConstructorCandidates
end

section
set_option warningAsError true

namespace ParserProofs.ConstructorFunctionConflict

structure Candidate where
  isConstructor : Bool
  isSynthetic : Bool
  hasSource : Bool
  isBundledStdlib : Bool
  isLowPriority : Bool
  isHidden : Bool
  isExpect : Bool
  isActual : Bool
  hasParent : Bool
  hasReceiver : Bool
  hasContextReceivers : Bool
  hasContextParameters : Bool
  isJVMTarget : Bool

inductive Comparison where
  | excluded
  | constructor
  | source
  | sourceThenJVMErased
  deriving DecidableEq

def comparison (candidate : Candidate) : Comparison :=
  if candidate.isSynthetic || !candidate.hasSource || candidate.isBundledStdlib ||
      candidate.isLowPriority || candidate.isHidden then
    .excluded
  else if candidate.isConstructor then
    .constructor
  else if candidate.isExpect || candidate.isActual || candidate.hasParent || candidate.hasReceiver ||
      candidate.hasContextReceivers || candidate.hasContextParameters then
    .excluded
  else if candidate.isJVMTarget then
    .sourceThenJVMErased
  else
    .source

theorem synthetic_candidates_are_excluded (candidate : Candidate)
    (synthetic : candidate.isSynthetic = true) :
    comparison candidate = .excluded := by
  simp [comparison, synthetic]

theorem valid_constructors_preserve_role (candidate : Candidate)
    (ctor : candidate.isConstructor = true) (synthetic : candidate.isSynthetic = false)
    (source : candidate.hasSource = true) (bundled : candidate.isBundledStdlib = false)
    (lowPriority : candidate.isLowPriority = false) (hidden : candidate.isHidden = false) :
    comparison candidate = .constructor := by
  simp [comparison, ctor, synthetic, source, bundled, lowPriority, hidden]

theorem erased_comparison_requires_jvm (candidate : Candidate)
    (selected : comparison candidate = .sourceThenJVMErased) :
    candidate.isJVMTarget = true := by
  unfold comparison at selected
  split at selected
  · contradiction
  split at selected
  · contradiction
  split at selected
  · contradiction
  split at selected
  · assumption
  · contradiction

end ParserProofs.ConstructorFunctionConflict
end

section
/-! Superclass constructor selection for object calls and generated no-arg constructors. -/

namespace ParserProofs.NoArgSuperConstructor

structure Candidate where
  arity : Nat
  defaultFlags : List Bool

def Candidate.acceptsNoArguments (candidate : Candidate) : Bool :=
  decide (candidate.arity ≤ candidate.defaultFlags.length) &&
    (candidate.defaultFlags.take candidate.arity).all id

private def preferEarlier (candidate : Candidate × Nat) (later : Option (Nat × Nat)) :
    Option (Nat × Nat) :=
  if candidate.1.acceptsNoArguments then
    match later with
    | some (arity, _) =>
      if candidate.1.arity ≤ arity then some (candidate.1.arity, candidate.2) else later
    | none => some (candidate.1.arity, candidate.2)
  else later

inductive Plan where
  | delegate (index : Nat)
  | implicitEnumSuper
  | missingSuper
  deriving DecidableEq

def plan (candidates : List Candidate) (isEnum : Bool) : Plan :=
  match candidates.zipIdx.foldr preferEarlier none with
  | some (_, index) => .delegate index
  | none => if isEnum then .implicitEnumSuper else .missingSuper

theorem rejectsMissingFlags (candidate : Candidate)
    (missing : candidate.defaultFlags.length < candidate.arity) :
    candidate.acceptsNoArguments = false := by
  simp [Candidate.acceptsNoArguments, Nat.not_le_of_gt missing]

theorem acceptsZeroArity (flags : List Bool) :
    (Candidate.mk 0 flags).acceptsNoArguments = true := by
  simp [Candidate.acceptsNoArguments]

theorem selectedHead (candidate : Candidate) (index arity nextIndex : Nat)
    (applicable : candidate.acceptsNoArguments = true) (smallerOrEqual : candidate.arity ≤ arity) :
    preferEarlier (candidate, index) (some (arity, nextIndex)) = some (candidate.arity, index) := by
  simp [preferEarlier, applicable, smallerOrEqual]

theorem keepsShorter (candidate : Candidate) (index arity nextIndex : Nat)
    (shorter : arity < candidate.arity) :
    preferEarlier (candidate, index) (some (arity, nextIndex)) = some (arity, nextIndex) := by
  simp [preferEarlier, Nat.not_le_of_gt shorter]

theorem emptySuperclassPlan (isEnum : Bool) :
    plan [] isEnum = (if isEnum then .implicitEnumSuper else .missingSuper) := by
  rfl

end ParserProofs.NoArgSuperConstructor

namespace ParserProofs.ObjectSuperConstructor

abbrev Signature := Option (List UInt64)

def matchesArity (argumentCount : Nat) : Signature → Bool
  | none => false
  | some parameters => parameters.length == argumentCount

def matchesTypes (arguments parameters : List UInt64) : Bool :=
  (arguments.zip parameters).all fun (argument, parameter) =>
    argument == 0 || parameter == 0 || argument == parameter

def preferUnique (firstArity : Nat) : List Nat → Nat
  | [unique] => unique
  | _ => firstArity

def select (arguments : List UInt64) (candidates : List Signature) : Option Nat :=
  let arityMatches := candidates.zipIdx.filter fun (signature, _) =>
    matchesArity arguments.length signature
  match arityMatches with
  | [] => candidates.head?.map fun _ => 0
  | (_, first) :: _ =>
    let typeMatches := arityMatches.filterMap fun (signature, index) =>
      signature.bind fun parameters =>
        if matchesTypes arguments parameters then some index else none
    some (preferUnique first typeMatches)

theorem unknownArgumentMatches (parameter : UInt64) : matchesTypes [0] [parameter] = true := by
  simp [matchesTypes]

theorem typeParameterMatches (argument : UInt64) : matchesTypes [argument] [0] = true := by
  simp [matchesTypes]

theorem uniqueTypeMatchWins (first unique : Nat) : preferUnique first [unique] = unique := rfl

theorem ambiguousTypesKeepFirstArity (first left right : Nat) (rest : List Nat) :
    preferUnique first (left :: right :: rest) = first := rfl

theorem noTypeMatchKeepsFirstArity (first : Nat) : preferUnique first [] = first := rfl

theorem noArityMatchKeepsFirstCandidate (arguments : List UInt64) (signature : Signature)
    (rest : List Signature)
    (noMatch : ((signature :: rest).zipIdx.filter fun (candidate, _) =>
      matchesArity arguments.length candidate) = []) :
    select arguments (signature :: rest) = some 0 := by
  unfold select
  rw [noMatch]
  rfl

end ParserProofs.ObjectSuperConstructor
end

end

section

/- Original module: ConstructorThisReceivers. -/

namespace ParserProofs.ConstructorThisReceivers

structure ReceiverSource where
  offset : Nat
  type : UInt64
  companionType : Option UInt64 := none

def tower (errorType : UInt64) (thisReceiver implicitReceiver : Option ReceiverSource)
    (implicitStack outerReceivers : List ReceiverSource) : Array Nat := Id.run do
  let sources := thisReceiver.toList ++ implicitReceiver.toList ++
    implicitStack.reverse ++ outerReceivers.reverse
  let mut seen : Std.HashSet UInt64 := {}
  let mut offsets := #[]
  for source in sources do
    if source.type == errorType || seen.contains source.type then
      continue
    seen := seen.insert source.type
    offsets := offsets.push source.offset
    if let some companion := source.companionType then
      unless seen.contains companion do
        seen := seen.insert companion
        offsets := offsets.push (source.offset + 1)
  return offsets

def firstCompatible (compatibility : List UInt8) : Option Nat :=
  compatibility.findIdx? (· != 0)

theorem firstCompatible_earliest (compatibility : List UInt8) (index : Nat) :
    firstCompatible compatibility = some index ↔
      ∃ h : index < compatibility.length,
        compatibility[index] ≠ 0 ∧
        ∀ earlier (before : earlier < index),
          compatibility[earlier]'(Nat.lt_trans before h) = 0 := by
  simpa [firstCompatible] using
    (List.findIdx?_eq_some_iff_getElem (xs := compatibility) (p := (· != 0)) (i := index))

-- The proof-level fold lets the examples rewrite finite set membership without unfolding the hash table.
private theorem tower_fold (errorType : UInt64)
    (thisReceiver implicitReceiver : Option ReceiverSource)
    (implicitStack outerReceivers : List ReceiverSource) :
    tower errorType thisReceiver implicitReceiver implicitStack outerReceivers =
      let sources := thisReceiver.toList ++ implicitReceiver.toList ++
        implicitStack.reverse ++ outerReceivers.reverse
      (sources.foldl (fun (state : Std.HashSet UInt64 × Array Nat) source =>
        if source.type == errorType || state.1.contains source.type then state
        else
          let seen := state.1.insert source.type
          let offsets := state.2.push source.offset
          source.companionType.elim (seen, offsets) (fun companion =>
            if seen.contains companion then (seen, offsets)
            else (seen.insert companion, offsets.push (source.offset + 1)))) (∅, #[])).2 := by
  have branch (state : Std.HashSet UInt64 × Array Nat) (source : ReceiverSource) :
      (if source.type == errorType || state.1.contains source.type then
        (pure (.yield (state.1, state.2)) : Id (ForInStep (Std.HashSet UInt64 × Array Nat)))
      else
        match source.companionType with
        | some companion =>
          if (state.1.insert source.type).contains companion then
            pure (.yield (state.1.insert source.type, state.2.push source.offset))
          else pure (.yield ((state.1.insert source.type).insert companion,
            (state.2.push source.offset).push (source.offset + 1)))
        | _ => pure (.yield (state.1.insert source.type, state.2.push source.offset))) =
      pure (.yield (if source.type == errorType || state.1.contains source.type then state
        else
          let seen := state.1.insert source.type
          let offsets := state.2.push source.offset
          source.companionType.elim (seen, offsets) (fun companion =>
            if seen.contains companion then (seen, offsets)
            else (seen.insert companion, offsets.push (source.offset + 1))))) := by
    split
    · rfl
    · cases source.companionType with
      | none => rfl
      | some companion =>
        change (if (state.1.insert source.type).contains companion then _ else _) =
          (pure (ForInStep.yield (if (state.1.insert source.type).contains companion then _ else _)) : Id (ForInStep (Std.HashSet UInt64 × Array Nat)))
        split <;> rfl
  unfold tower
  rw [show (fun source state => _) = (fun source state => pure (ForInStep.yield _)) from
    funext fun source => funext fun state => branch state source]
  simp only [List.forIn_pure_yield_eq_foldl]
  rfl

theorem tower_source_order_instance :
    tower 0 (some ⟨0, 10, some 11⟩) (some ⟨2, 20, some 21⟩)
      [⟨4, 30, none⟩, ⟨6, 40, some 41⟩]
      [⟨8, 50, none⟩, ⟨10, 60, some 61⟩] =
      #[0, 1, 2, 3, 6, 7, 4, 10, 11, 8] := by
  simp [tower_fold, Std.HashSet.mem_insert]

theorem tower_deduplicates_types_and_skips_rejected_sources_instance :
    tower 0 (some ⟨0, 10, some 11⟩) (some ⟨2, 10, some 12⟩)
      [⟨4, 11, some 13⟩, ⟨6, 0, some 14⟩]
      [⟨8, 20, some 21⟩, ⟨10, 30, some 11⟩] =
      #[0, 1, 10, 8, 9] := by
  simp [tower_fold, Std.HashSet.mem_insert]

end ParserProofs.ConstructorThisReceivers

end
