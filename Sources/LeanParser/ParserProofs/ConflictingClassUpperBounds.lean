namespace ParserProofs.ConflictingClassUpperBounds

inductive BoundKind where
  | other
  | primitive
  | stringStruct
  | classType
  | interfaceType

def BoundKind.isClassLike : BoundKind → Bool
  | .primitive | .stringStruct | .classType => true
  | .interfaceType | .other => false

def firstConflict [Monad m] (count : Nat) (kindAt : Nat → m BoundKind)
    (isSubtype : Nat → Nat → m Bool) : m (Option (Nat × Nat)) := do
  if count < 2 then return none

  let mut classLike := #[]
  for index in [:count] do
    if (← kindAt index).isClassLike then
      classLike := classLike.push index

  for i in [:classLike.size] do
    let left := classLike[i]!
    for j in [i + 1:classLike.size] do
      let right := classLike[j]!
      unless ← isSubtype left right do
        unless ← isSubtype right left do
          return some (left, right)

  return none

end ParserProofs.ConflictingClassUpperBounds
