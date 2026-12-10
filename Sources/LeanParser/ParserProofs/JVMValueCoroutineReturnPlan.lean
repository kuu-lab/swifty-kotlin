namespace ParserProofs

inductive JVMValueCoroutineReturnPlan where
  | preserve
  | markerThenUnbox
  | markerThenNullThenUnbox
  deriving DecidableEq

def planJVMValueCoroutineReturn (isAbstract : Bool) (initialBoxNullable : Option Bool) :
    JVMValueCoroutineReturnPlan :=
  if isAbstract then .preserve
  else match initialBoxNullable with
    | none => .preserve
    | some false => .markerThenUnbox
    | some true => .markerThenNullThenUnbox

theorem abstractJVMValueCoroutineReturnPreserves (initialBoxNullable : Option Bool) :
    planJVMValueCoroutineReturn true initialBoxNullable = .preserve := rfl

theorem absentInitialBoxPreserves (isAbstract : Bool) :
    planJVMValueCoroutineReturn isAbstract none = .preserve := by
  cases isAbstract <;> rfl

theorem nonnullInitialBoxChecksMarkerBeforeUnboxing :
    planJVMValueCoroutineReturn false (some false) = .markerThenUnbox := rfl

theorem nullableInitialBoxChecksMarkerAndNullBeforeUnboxing :
    planJVMValueCoroutineReturn false (some true) = .markerThenNullThenUnbox := rfl

end ParserProofs
