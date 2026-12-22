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
