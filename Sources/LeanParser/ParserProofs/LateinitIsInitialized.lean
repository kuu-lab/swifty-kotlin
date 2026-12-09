namespace ParserProofs.LateinitIsInitialized

inductive Query where
  | valueIsKProperty0
  | isUnbound
  | propertyFlags
  | owner
  | declaringFile
  | parent
  deriving DecidableEq

inductive Decision where
  | deferToMemberLookup
  | accept
  | requiresPropertyLiteral
  | requiresLateinitProperty
  | inaccessibleBackingField
  deriving DecidableEq

def absent : UInt64 := 0xffffffffffffffff
def packageOwner : UInt64 := 0xfffffffffffffffe

def enclosingContains [Monad m] (parent : UInt64 → m UInt64) (owner : UInt64) :
    Nat → UInt64 → m Bool
  | 0, _ => pure false
  | fuel + 1, scope => do
    if scope == absent then return false
    if scope == owner then return true
    enclosingContains parent owner fuel (← parent scope)

def decide [Monad m] (literal : Bool) (currentFile enclosingClass : UInt64)
    (symbolCount : Nat) (query : Query → UInt64 → m UInt64) : m Decision := do
  if !literal then
    return if (← query .valueIsKProperty0 0) != 0 then .requiresPropertyLiteral
      else .deferToMemberLookup
  if (← query .isUnbound 0) != 0 then return .deferToMemberLookup
  if (← query .propertyFlags 0) != 3 then return .requiresLateinitProperty
  let owner ← query .owner 0
  if owner == absent then return .accept
  let accessible ← if owner == packageOwner then
    pure ((← query .declaringFile 0) == currentFile)
  else
    enclosingContains (query .parent) owner symbolCount enclosingClass
  return if accessible then .accept else .inaccessibleBackingField

theorem nonLiteralUsesOnlyValueType (file scope : UInt64) (count : Nat)
    (query : Query → UInt64 → UInt64) :
    decide (m := Id) false file scope count query =
      (if query .valueIsKProperty0 0 != 0 then Decision.requiresPropertyLiteral
        else Decision.deferToMemberLookup) := by
  rfl

theorem unboundDefers (file scope : UInt64) (count : Nat)
    (query : Query → UInt64 → UInt64) (unbound : query .isUnbound 0 ≠ 0) :
    decide (m := Id) true file scope count query = .deferToMemberLookup := by
  simp [decide, unbound, pure, bind]

theorem enclosingContainsOwner (parent : UInt64 → Id UInt64) (owner : UInt64)
    (fuel : Nat) (known : owner ≠ absent) :
    enclosingContains parent owner (fuel + 1) owner = true := by
  simp [enclosingContains, known, pure, bind]

end ParserProofs.LateinitIsInitialized
