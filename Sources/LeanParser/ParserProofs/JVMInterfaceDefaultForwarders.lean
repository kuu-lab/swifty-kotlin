namespace ParserProofs.JVMInterfaceDefaultForwarders

def mostSpecific (strictSubtypes : Array UInt64) (count : Nat) : Array UInt64 := Id.run do
  let mut selected := #[]
  let interfaces := List.range count
  for candidate in interfaces do
    let hasSubtype := interfaces.any fun other =>
      strictSubtypes[other * count + candidate]! != 0
    if !hasSubtype then
      selected := selected.push candidate.toUInt64
  return selected

structure Candidate where
  origin : UInt64
  declaration : UInt64
  source : Bool
  abstract : Bool
  shadowed : Bool
  hasLegacyDefault : Bool

inductive Dispatch where
  | source
  | foreignSpecial
  | foreignLegacy
  deriving DecidableEq

def dispatch (candidate : Candidate) : Dispatch :=
  if candidate.source then .source
  else if candidate.hasLegacyDefault then .foreignLegacy
  else .foreignSpecial

def eligible (candidate : Candidate) : Bool :=
  if candidate.source then !candidate.abstract else !candidate.shadowed

def replaces (strictDeclarationSubtype : UInt64 → UInt64 → Bool) (candidate prior : Candidate) : Bool :=
  if candidate.declaration != 0 && prior.declaration != 0 then
    strictDeclarationSubtype candidate.declaration prior.declaration
  else
    -- Distinct most-specific direct interfaces cannot be subtypes of each other.
    candidate.origin == prior.origin

def select (inheritedClassMethod : Bool) (existingPrivate : List Bool) (candidates : List Candidate)
    (strictDeclarationSubtype : UInt64 → UInt64 → Bool) : Option (Nat × Dispatch) :=
  if inheritedClassMethod || !existingPrivate.all id then none
  else
    let winner := candidates.zipIdx.foldl (fun prior (candidate, index) =>
      if !eligible candidate then prior
      else match prior with
        | none => some (candidate, index)
        | some (old, _) =>
          if replaces strictDeclarationSubtype candidate old then
            some (candidate, index)
          else prior) none
    winner.map fun (candidate, index) => (index, dispatch candidate)

theorem inheritedClassMethodBlocks (existing : List Bool) (candidates : List Candidate) (relation) :
    select true existing candidates relation = none := by simp [select]

theorem nonPrivateExistingBlocks (existing : List Bool) (candidates : List Candidate) (relation)
    (h : existing.all id = false) :
    select false existing candidates relation = none := by simp [select, h]

theorem abstractSourceCannotForward (candidate : Candidate)
    (source : candidate.source = true) (abstract : candidate.abstract = true) :
    eligible candidate = false := by simp [eligible, source, abstract]

theorem shadowedForeignCannotForward (candidate : Candidate)
    (source : candidate.source = false) (shadowed : candidate.shadowed = true) :
    eligible candidate = false := by simp [eligible, source, shadowed]

theorem knownDeclarationControlsReplacement (relation : UInt64 → UInt64 → Bool)
    (candidate prior : Candidate) (current : candidate.declaration ≠ 0) (previous : prior.declaration ≠ 0) :
    replaces relation candidate prior = relation candidate.declaration prior.declaration := by
  simp [replaces, current, previous]

end ParserProofs.JVMInterfaceDefaultForwarders
