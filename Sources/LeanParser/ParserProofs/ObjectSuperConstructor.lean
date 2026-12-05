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
