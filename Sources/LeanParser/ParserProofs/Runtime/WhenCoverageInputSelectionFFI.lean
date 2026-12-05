import ParserProofs.WhenCoverageInputSelection

set_option warningAsError true

namespace WhenCoverageInputSelection.FFI

@[export kswiftk_lean_when_coverage_input_selection_from_scalars]
def fromScalars
    (conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded : UInt8) : IO UInt64 := do
  let actions := WhenCoverageInputSelection.selectInput
    conditionKind.toNat conditionValue.toNat conditionTypeIsBoolean.toNat checksSubject.toNat
    hasTargetType.toNat isNegated.toNat isGuarded.toNat
  return UInt64.ofNat actions

end WhenCoverageInputSelection.FFI
