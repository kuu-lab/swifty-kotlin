set_option warningAsError true

namespace ParserProofs.ClassBodyInitOrder

inductive MemberKind where
  | ignored
  | property
  | initBlock
  deriving DecidableEq

inductive Entry where
  | property (index : Nat)
  | initBlock (index : Nat)
  deriving DecidableEq

private def collect : List MemberKind → Nat → Nat → List Entry → List Entry
  | [], _, _, reversed => reversed.reverse
  | .ignored :: rest, propertyIndex, initIndex, reversed =>
    collect rest propertyIndex initIndex reversed
  | .property :: rest, propertyIndex, initIndex, reversed =>
    collect rest (propertyIndex + 1) initIndex (.property propertyIndex :: reversed)
  | .initBlock :: rest, propertyIndex, initIndex, reversed =>
    collect rest propertyIndex (initIndex + 1) (.initBlock initIndex :: reversed)

def plan (members : List MemberKind) (constructorPropertyCount : Nat) : List Entry :=
  collect members constructorPropertyCount 0 []

private theorem collect_prefix (members : List MemberKind) (propertyIndex initIndex : Nat)
    (reversed : List Entry) :
    collect members propertyIndex initIndex reversed =
      reversed.reverse ++ collect members propertyIndex initIndex [] := by
  induction members generalizing propertyIndex initIndex reversed with
  | nil => simp [collect]
  | cons member rest ih =>
    cases member
    · exact ih propertyIndex initIndex reversed
    · simp only [collect]
      rw [ih (propertyIndex + 1) initIndex (.property propertyIndex :: reversed),
        ih (propertyIndex + 1) initIndex [.property propertyIndex]]
      simp [List.append_assoc]
    · simp only [collect]
      rw [ih propertyIndex (initIndex + 1) (.initBlock initIndex :: reversed),
        ih propertyIndex (initIndex + 1) [.initBlock initIndex]]
      simp [List.append_assoc]

private theorem collect_in_source_order (members : List MemberKind) (p i : Nat) :
    collect members p i [] = match members with
      | [] => []
      | .ignored :: rest => collect rest p i []
      | .property :: rest => .property p :: collect rest (p + 1) i []
      | .initBlock :: rest => .initBlock i :: collect rest p (i + 1) [] := by
  cases members with
  | nil => rfl
  | cons member rest =>
    cases member with
    | ignored => rfl
    | property => exact collect_prefix rest (p + 1) i [.property p]
    | initBlock => exact collect_prefix rest p (i + 1) [.initBlock i]

theorem plan_interleaves_members_after_constructor_properties :
    plan [.initBlock, .property, .ignored, .property, .initBlock, .property] 2 =
      [.initBlock 0, .property 2, .property 3, .initBlock 1, .property 4] := by
  decide

end ParserProofs.ClassBodyInitOrder
