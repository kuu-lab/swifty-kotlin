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
