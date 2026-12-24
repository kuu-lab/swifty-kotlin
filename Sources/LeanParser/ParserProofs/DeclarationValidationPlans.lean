section

namespace ParserProofs.ObjectOwnerPosition

inductive OwnerKind where
  | file | function | classDecl | enumDecl | interfaceDecl
  | objectDecl | companionObject | enumEntry | annotationClass
  deriving DecidableEq

def isLocalSite (owner : OwnerKind) (isLocalOwner : Bool) : Bool :=
  match owner with
  | .file => false
  | .function | .enumEntry => true
  | _ => isLocalOwner

def allowsCompanion (owner : OwnerKind) (isLocalOwner : Bool) : Bool :=
  match owner with
  | .classDecl | .enumDecl | .interfaceDecl | .annotationClass => !isLocalOwner
  | _ => false

def rejectsObject (owner : OwnerKind) (isLocalOwner isCompanion : Bool) : Bool :=
  if isCompanion then !allowsCompanion owner isLocalOwner else isLocalSite owner isLocalOwner

theorem enum_entry_rejects_either_object (isLocalOwner isCompanion : Bool) :
    rejectsObject .enumEntry isLocalOwner isCompanion = true := by
  cases isCompanion <;> rfl

theorem function_rejects_either_object (isLocalOwner isCompanion : Bool) :
    rejectsObject .function isLocalOwner isCompanion = true := by
  cases isCompanion <;> rfl

theorem file_accepts_only_named_objects (isLocalOwner isCompanion : Bool) :
    rejectsObject .file isLocalOwner isCompanion = isCompanion := by
  cases isCompanion <;> rfl

theorem local_nominal_rejects_either_object (owner : OwnerKind) (isCompanion : Bool)
    (notFile : owner ≠ .file) : rejectsObject owner true isCompanion = true := by
  cases owner <;> cases isCompanion <;> simp_all [rejectsObject, allowsCompanion, isLocalSite]

theorem nonlocal_annotation_accepts_either_object (isCompanion : Bool) :
    rejectsObject .annotationClass false isCompanion = false := by
  cases isCompanion <;> rfl

end ParserProofs.ObjectOwnerPosition

end

section

namespace ParserProofs.DeclarationModifierConflicts

inductive Modifier where
  | abstract | final | openModifier | privateModifier | overrideModifier
  | expect | actual | sealed | data | inner | value | inlineModifier
  deriving BEq, DecidableEq

inductive Kind where
  | member | classDecl

abbrev Pair := Modifier × Modifier

def conflictPairs : Kind → List Pair
  | .member =>
    [(.abstract, .final), (.final, .openModifier), (.privateModifier, .openModifier),
      (.privateModifier, .abstract), (.privateModifier, .overrideModifier), (.expect, .actual)]
  | .classDecl =>
    [(.abstract, .final), (.sealed, .final), (.final, .openModifier), (.data, .inner),
      (.data, .openModifier), (.data, .abstract), (.data, .sealed), (.data, .value),
      (.inlineModifier, .data), (.sealed, .openModifier), (.sealed, .inner)]

def partnerInPair (modifier : Modifier) (pair : Pair) : Option Modifier :=
  if modifier == pair.1 then some pair.2
  else if modifier == pair.2 then some pair.1
  else none

def firstPartner (modifier : Modifier) (pairs : List Pair) : Option Modifier :=
  pairs.findSome? (partnerInPair modifier)

def eligible (invalid : Modifier → Bool) (active : List Pair) (modifier : Modifier) : Bool :=
  !invalid modifier || active.any (fun pair => pair.2 == modifier)

def emissions (kind : Kind) (present invalid : Modifier → Bool) : List Pair :=
  let active := (conflictPairs kind).filter (fun pair => present pair.1 && present pair.2)
  let ordered := (active.flatMap (fun (first, second) => [first, second])).eraseDups
  (ordered.filter (eligible invalid active)).filterMap fun modifier =>
    (firstPartner modifier active).map (modifier, ·)

theorem first_partner (modifier : Modifier) (before after : List Pair) (pair : Pair)
    (noEarlierMatch : before.all (fun earlier => (partnerInPair modifier earlier).isNone) = true) :
    firstPartner modifier (before ++ pair :: after) =
      (partnerInPair modifier pair).orElse (fun _ => firstPartner modifier after) := by
  induction before with
  | nil =>
    cases h : partnerInPair modifier pair <;> simp [firstPartner, h, Option.orElse]
  | cons earlier rest ih =>
    simp only [List.all_cons, Bool.and_eq_true] at noEarlierMatch
    have h : partnerInPair modifier earlier = none := by
      cases he : partnerInPair modifier earlier <;> simp_all
    simpa [firstPartner, List.findSome?, h] using ih noEarlierMatch.2

theorem invalid_requires_second_position (invalid : Modifier → Bool) (active : List Pair)
    (modifier : Modifier) (h : invalid modifier = true) :
    eligible invalid active modifier = active.any (fun pair => pair.2 == modifier) := by
  simp [eligible, h]

end ParserProofs.DeclarationModifierConflicts

end
