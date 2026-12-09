namespace ParserProofs.ImportedObjectDispatchReceivers

abbrev Atom := UInt64

structure Import where
  index : Nat
  wildcard : Bool
  lastName : Option Atom
  alias : Option Atom

def Import.isVisibleAs (decl : Import) (name : Atom) : Bool :=
  decl.wildcard || (decl.alias.or decl.lastName == some name)

def Import.matchesMember (decl : Import) (member : Atom) : Bool :=
  decl.wildcard || decl.lastName == some member

structure Lookup (m : Type → Type) where
  functionName : Atom → m (Option Atom)
  accessorProperty : Atom → m (Option Atom)
  parent : Atom → m (Option Atom)
  isProperty : Atom → m Bool
  symbolName : Atom → m (Option Atom)
  extensionOwner : Atom → m (Option Atom)
  isDispatchOwner : Atom → m Bool
  lookupImport : Import → m Nat
  isJavaMethod : Atom → m Bool
  companion : Nat → m (Option Atom)
  derivedObject : Nat → Atom → m (Option Atom)

private def resolveImport [Monad m] (lookup : Lookup m) (candidate owner : Atom)
    (decl : Import) : m (Option Atom) := do
  let count ← lookup.lookupImport decl
  if ← lookup.isJavaMethod candidate then
    for i in [:count] do
      if (← lookup.companion i) == some owner then
        return some owner
  for i in [:count] do
    if let some object ← lookup.derivedObject i owner then
      return some object
  return none

def resolveCandidate [Monad m] (lookup : Lookup m) (imports : Array Import)
    (candidate : Atom) : m (Option Atom) := do
  let some functionName ← lookup.functionName candidate | return none
  let mut property ← lookup.accessorProperty candidate
  if property.isNone then
    if let some parent ← lookup.parent candidate then
      if ← lookup.isProperty parent then
        property := some parent
  let member ← match property with
    | some accessor => (·.getD functionName) <$> lookup.symbolName accessor
    | none => pure functionName
  let mut owner ← lookup.extensionOwner candidate
  if owner.isNone then
    if let some accessor := property then
      owner ← lookup.parent accessor
  if owner.isNone then
    owner ← lookup.parent candidate
  let some dispatchOwner := owner | return none
  if !(← lookup.isDispatchOwner dispatchOwner) then
    return none
  for decl in imports do
    if decl.matchesMember member then
      if let some receiver ← resolveImport lookup candidate dispatchOwner decl then
        return some receiver
  return none

theorem aliasExposesOriginalMember (index : Nat) (original alias : Atom) :
    (Import.mk index false (some original) (some alias)).isVisibleAs alias = true ∧
    (Import.mk index false (some original) (some alias)).matchesMember original = true := by
  simp [Import.isVisibleAs, Import.matchesMember, Option.or]

theorem wildcardExposesAnyMember (index : Nat) (lastName alias : Option Atom) (name member : Atom) :
    (Import.mk index true lastName alias).isVisibleAs name = true ∧
    (Import.mk index true lastName alias).matchesMember member = true := by
  simp [Import.isVisibleAs, Import.matchesMember]

end ParserProofs.ImportedObjectDispatchReceivers
