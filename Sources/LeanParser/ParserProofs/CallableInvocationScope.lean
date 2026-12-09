namespace ParserProofs.CallableInvocationScope

inductive NamedImport where
  | unrelated
  | unaliased
  | matchingAlias
  | differentAlias
  deriving DecidableEq

structure Lookup where
  hasNominalOwner : Unit → Bool
  isMemberExtension : Unit → Bool
  importCount : Unit → Option Nat
  namedImport : Nat → NamedImport
  isSamePackage : Unit → Bool
  hasWildcardImport : Unit → Bool

def hasNamedImport (lookup : Nat → NamedImport) (index : Nat) : Nat → Bool
  | 0 => false
  | remaining + 1 =>
    match lookup index with
    | .unaliased | .matchingAlias => true
    | .unrelated | .differentAlias => hasNamedImport lookup (index + 1) remaining

def priority (isLocal : Bool) (lookup : Lookup) : UInt8 :=
  if isLocal then 1
  else if lookup.hasNominalOwner () then
    if lookup.isMemberExtension () then 1 else 0
  else match lookup.importCount () with
    | none => 0
    | some count =>
      if hasNamedImport lookup.namedImport 0 count then 2
      else if lookup.isSamePackage () then 3
      else if lookup.hasWildcardImport () then 4
      else 5

theorem local_precedes_lookup (lookup : Lookup) : priority true lookup = 1 := rfl

theorem nominal_owner_precedes_imports (lookup : Lookup) (owner : lookup.hasNominalOwner () = true) :
    priority false lookup = (if lookup.isMemberExtension () then 1 else 0) := by
  simp [priority, owner]

theorem explicit_import_precedes_package
    (lookup : Lookup) (count : Nat) (owner : lookup.hasNominalOwner () = false)
    (file : lookup.importCount () = some count) (named : hasNamedImport lookup.namedImport 0 count = true) :
    priority false lookup = 2 := by
  simp [priority, owner, file, named]

theorem same_package_precedes_wildcard
    (lookup : Lookup) (count : Nat) (owner : lookup.hasNominalOwner () = false)
    (file : lookup.importCount () = some count) (named : hasNamedImport lookup.namedImport 0 count = false)
    (samePackage : lookup.isSamePackage () = true) :
    priority false lookup = 3 := by
  simp [priority, owner, file, named, samePackage]

end ParserProofs.CallableInvocationScope
