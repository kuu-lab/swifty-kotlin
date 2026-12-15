namespace ParserProofs.SuperReference

inductive SymbolKind where
  | other | classType | interface | enumClass | field
  deriving BEq, DecidableEq

def SymbolKind.isSuperclass : SymbolKind → Bool
  | .classType | .enumClass => true
  | _ => false

structure Candidate where
  name : UInt64
  kind : SymbolKind

structure Query where
  candidates : List Candidate
  qualifier : Option UInt64
  isLabeled : Bool
  receiver : Option UInt64
  receiverName : Option UInt64
  receiverKind : SymbolKind
  enclosingClass : Option UInt64
  enumEntrySuperOwner : Option UInt64
  declarationParentKind : SymbolKind
  declarationGrandparent : Option UInt64

inductive Resolution where
  | noSuperclass
  | noQualifiedSupertype
  | enumEntrySuper
  | implicitReceiver
  | receiver
  | direct (index : Nat)
  deriving DecidableEq

def chooseQualified (name : UInt64) (candidates : List Candidate) : Resolution :=
  match candidates.findIdx? (fun candidate =>
    candidate.name == name && (candidate.kind.isSuperclass || candidate.kind == .interface)) with
  | some index => .direct index
  | none => .noQualifiedSupertype

def chooseUnqualified (candidates : List Candidate) : Resolution :=
  match candidates.findIdx? (fun candidate => candidate.kind.isSuperclass) with
  | some index => .direct index
  | none =>
    if candidates.any (fun candidate => candidate.kind == .interface) then .receiver
    else .noSuperclass

def resolve (query : Query) : Resolution :=
  let bare := query.qualifier.isNone && !query.isLabeled
  if bare && query.enumEntrySuperOwner.isSome && query.enumEntrySuperOwner == query.enclosingClass then
    .enumEntrySuper
  else match query.receiver with
  | none => .noSuperclass
  | some receiver =>
    let entryBody := query.enclosingClass == some receiver && query.receiverKind == .enumClass &&
      query.declarationParentKind == .field && query.declarationGrandparent == some receiver
    match query.qualifier with
    | some qualifier =>
      if entryBody && query.enumEntrySuperOwner == some receiver && query.receiverName == some qualifier then
        .enumEntrySuper
      else
        chooseQualified qualifier query.candidates
    | none =>
      if bare && entryBody then .implicitReceiver
      else chooseUnqualified query.candidates

theorem qualified_prefers_first_matching_interface (name : UInt64) (rest : List Candidate) :
    chooseQualified name (⟨name, .interface⟩ :: rest) = .direct 0 := by
  have interfaceMatches : (SymbolKind.interface == SymbolKind.interface) = true := rfl
  simp [chooseQualified, List.findIdx?, List.findIdx?.go, SymbolKind.isSuperclass, interfaceMatches]

theorem unqualified_prefers_class_after_interface (name superclassName : UInt64)
    (rest : List Candidate) :
    chooseUnqualified (⟨name, .interface⟩ :: ⟨superclassName, .classType⟩ :: rest) = .direct 1 :=
  rfl

theorem unqualified_interface_only_uses_receiver (name : UInt64) :
    chooseUnqualified [⟨name, .interface⟩] = .receiver :=
  rfl

end ParserProofs.SuperReference
