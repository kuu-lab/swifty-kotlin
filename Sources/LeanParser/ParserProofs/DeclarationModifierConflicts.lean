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
    cases h : partnerInPair modifier pair <;> simp [firstPartner, List.findSome?, h, Option.orElse]
  | cons earlier rest ih =>
    simp only [List.all_cons, Bool.and_eq_true] at noEarlierMatch
    have h : partnerInPair modifier earlier = none := by
      cases he : partnerInPair modifier earlier <;> simp_all
    simpa [firstPartner, List.findSome?, h] using ih noEarlierMatch.2

theorem invalid_requires_second_position (invalid : Modifier → Bool) (active : List Pair)
    (modifier : Modifier) (h : invalid modifier = true) :
    eligible invalid active modifier = active.any (fun pair => pair.2 == modifier) := by
  simp [eligible, h]

example :
    emissions .member
      (fun modifier => [.abstract, .final, .openModifier, .privateModifier].contains modifier)
      (fun modifier => modifier != .privateModifier) =
        [(.abstract, .final), (.final, .abstract), (.openModifier, .final),
          (.privateModifier, .openModifier)] := by decide

example :
    emissions .member (fun modifier => [.abstract, .final, .openModifier].contains modifier)
      (fun _ => true) = [(.final, .abstract), (.openModifier, .final)] := by decide

end ParserProofs.DeclarationModifierConflicts
