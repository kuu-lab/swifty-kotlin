import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

private def allBareAccessorChildren (input : Input) (index : Nat) : Nat → Bool
  | 0 => true
  | count + 1 =>
    let kind := (input.get index).kind
    (kind == .accessorKeyword || kind == .semicolon) &&
      allBareAccessorChildren input (index + 1) count

def isBarePropertyAccessor (input : Input) : Bool :=
  allBareAccessorChildren input 0 input.count

private theorem allBareAccessorChildrenIff :
    allBareAccessorChildren input index count = true ↔
      ∀ child, index ≤ child → child < index + count →
        (input.get child).kind = .accessorKeyword ∨ (input.get child).kind = .semicolon := by
  induction count generalizing index with
  | zero =>
    simp only [allBareAccessorChildren, Nat.add_zero, true_iff]
    intro child lower upper
    omega
  | succ count ih =>
    simp only [allBareAccessorChildren, Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, ih]
    constructor
    · rintro ⟨first, rest⟩ child lower upper
      by_cases same : child = index
      · simpa [same] using first
      · exact rest child (by omega) (by omega)
    · intro all
      exact ⟨all index (by omega) (by omega), fun child lower upper =>
        all child (by omega) (by omega)⟩

theorem isBarePropertyAccessorIff :
    isBarePropertyAccessor input = true ↔
      ∀ child, child < input.count →
        (input.get child).kind = .accessorKeyword ∨ (input.get child).kind = .semicolon := by
  simp [isBarePropertyAccessor, allBareAccessorChildrenIff]

theorem barePropertyAccessorRejectsModifierAnnotationOrNode
    (inBounds : child < input.count)
    (disallowed : (input.get child).kind = .modifier ∨ (input.get child).kind = .at ∨
      (input.get child).kind = .nonToken) :
    isBarePropertyAccessor input = false := by
  cases result : isBarePropertyAccessor input
  · rfl
  · have accepted := (isBarePropertyAccessorIff.mp result) child inBounds
    rcases disallowed with kind | kind | kind <;> simp [kind] at accepted

end TypeArguments.FFI
