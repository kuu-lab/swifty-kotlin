namespace ParserProofs.AnnotationSymbolResolution

inductive Probe where
  | lexical (owner depth : Nat)
  | explicitImport (index : Nat)
  | samePackage
  | importedMember (index : Nat)
  | qualifiedWildcardMember (index : Nat)
  | absolute
  | defaultImport (index : Nat)
  | globalShortName
  deriving DecidableEq, Repr

structure ImportHeader where
  matchesName : Bool
  isWildcard : Bool

structure Search (m : Type → Type) (symbol : Type) where
  packageDepth : Nat
  ownerCount : Nat
  importCount : Nat
  qualified : Bool
  allowGlobalShortName : Bool
  ownerDepth : Nat → m Nat
  importHeader : Nat → m ImportHeader
  defaultImportCount : Unit → m Nat
  lookup : Probe → m (Option symbol)

def resolve [Monad m] (search : Search m symbol) : m (Option symbol) := do
  for owner in [:search.ownerCount] do
    let depth ← search.ownerDepth owner
    for offset in [:(depth - search.packageDepth)] do
      if let some symbol ← search.lookup (.lexical owner (depth - offset)) then
        return some symbol
  for index in [:search.importCount] do
    let header ← search.importHeader index
    if !header.isWildcard && header.matchesName then
      if let some symbol ← search.lookup (.explicitImport index) then
        return some symbol
  if let some symbol ← search.lookup .samePackage then
    return some symbol
  if search.qualified then
    for index in [:search.importCount] do
      if (← search.importHeader index).isWildcard then
        if let some symbol ← search.lookup (.qualifiedWildcardMember index) then
          return some symbol
    return ← search.lookup .absolute
  for index in [:search.importCount] do
    if (← search.importHeader index).matchesName then
      if let some symbol ← search.lookup (.explicitImport index) then
        return some symbol
    if let some symbol ← search.lookup (.importedMember index) then
      return some symbol
  for index in [:(← search.defaultImportCount ())] do
    if let some symbol ← search.lookup (.defaultImport index) then
      return some symbol
  if search.allowGlobalShortName then
    return ← search.lookup .globalShortName
  return none

end ParserProofs.AnnotationSymbolResolution
