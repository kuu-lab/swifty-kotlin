namespace ParserProofs.OverrideVisibility

inductive Visibility where
  | privateMember
  | internalMember
  | protectedMember
  | publicMember
  deriving DecidableEq

inductive Comparison where
  | equal
  | narrower
  | wider
  | incomparable
  deriving DecidableEq

def compare : Visibility → Visibility → Comparison
  | .privateMember, .privateMember
  | .internalMember, .internalMember
  | .protectedMember, .protectedMember
  | .publicMember, .publicMember => .equal
  | .privateMember, _ | _, .publicMember => .narrower
  | _, .privateMember | .publicMember, _ => .wider
  | .internalMember, .protectedMember | .protectedMember, .internalMember => .incomparable

def atMost (a b : Visibility) : Prop :=
  a = b ∨ a = .privateMember ∨ b = .publicMember

theorem atMost_refl (a : Visibility) : atMost a a :=
  Or.inl rfl

theorem atMost_antisymm (a b : Visibility) (hab : atMost a b) (hba : atMost b a) :
    a = b := by
  cases a <;> cases b <;> simp_all [atMost]

theorem atMost_trans (a b c : Visibility) (hab : atMost a b) (hbc : atMost b c) :
    atMost a c := by
  cases a <;> cases b <;> cases c <;> simp_all [atMost]

theorem compare_eq_iff (a b : Visibility) : compare a b = .equal ↔ a = b := by
  cases a <;> cases b <;> simp [compare]

theorem compare_narrower_iff (a b : Visibility) :
    compare a b = .narrower ↔ atMost a b ∧ a ≠ b := by
  cases a <;> cases b <;> simp [compare, atMost]

theorem compare_wider_iff (a b : Visibility) :
    compare a b = .wider ↔ atMost b a ∧ a ≠ b := by
  cases a <;> cases b <;> simp [compare, atMost]

theorem compare_incomparable_iff (a b : Visibility) :
    compare a b = .incomparable ↔ ¬ atMost a b ∧ ¬ atMost b a := by
  cases a <;> cases b <;> simp [compare, atMost]

end ParserProofs.OverrideVisibility
