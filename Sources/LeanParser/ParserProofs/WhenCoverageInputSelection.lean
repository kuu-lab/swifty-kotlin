set_option warningAsError true

namespace WhenCoverageInputSelection

def selectInput
    (conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded : Nat) : Nat :=
  if isGuarded != 0 then 0
  else if conditionKind == 1 then
    (if conditionValue == 1 then
      (if conditionTypeIsBoolean != 0 then 1 else 0)
    else
      (if conditionTypeIsBoolean != 0 then 2 else 0)) + 8
  else if conditionKind == 2 then 4
  else if conditionKind == 3 || conditionKind == 4 then 8
  else if conditionKind == 5 && checksSubject != 0 && hasTargetType != 0 then
    if isNegated != 0 then 32 else 16
  else 0

theorem guardedCoverageIsIgnored
    (conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded : Nat)
    (hGuarded : isGuarded != 0) :
    selectInput conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded = 0 := by
  simp [selectInput, hGuarded]

theorem booleanTrueSelectsBooleanAndName
    (conditionTypeIsBoolean checksSubject hasTargetType isNegated : Nat)
    (hType : conditionTypeIsBoolean != 0) :
    selectInput 1 1 conditionTypeIsBoolean checksSubject hasTargetType isNegated 0 = 9 := by
  simp [selectInput, hType]

theorem unrelatedTypeCheckIsIgnored
    (conditionValue conditionTypeIsBoolean hasTargetType isNegated : Nat) :
    selectInput 5 conditionValue conditionTypeIsBoolean 0 hasTargetType isNegated 0 = 0 := by
  simp [selectInput]

end WhenCoverageInputSelection
