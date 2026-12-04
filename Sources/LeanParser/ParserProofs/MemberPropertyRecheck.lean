set_option warningAsError true

namespace ParserProofs.MemberPropertyRecheck

@[inline] def needsRecheck
    (hasGetter hasInitializer hasDelegate hasBackingField hasNestedClasses : Bool) : Bool :=
  if hasInitializer || hasDelegate then
    hasNestedClasses
  else
    hasGetter && !hasBackingField

theorem matchesLegacy
    (hasGetter hasInitializer hasDelegate hasBackingField hasNestedClasses : Bool) :
    needsRecheck hasGetter hasInitializer hasDelegate hasBackingField hasNestedClasses =
      ((hasGetter && !hasInitializer && !hasDelegate && !hasBackingField) ||
        (hasNestedClasses && (hasInitializer || hasDelegate))) := by
  cases hasGetter <;> cases hasInitializer <;> cases hasDelegate <;>
    cases hasBackingField <;> cases hasNestedClasses <;> rfl

end ParserProofs.MemberPropertyRecheck
