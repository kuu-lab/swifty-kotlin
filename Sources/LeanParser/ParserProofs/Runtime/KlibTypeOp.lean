namespace ParserProofs.Runtime.KlibTypeOp

structure Input where
  operation : UInt8

structure Result where
  action : UInt8
  usesSubjectType : UInt8 := 0
  negatesResult : UInt8 := 0
  runtimeCallCanThrow : UInt8 := 0

private inductive Action where
  | invalid | typeTest | checkedCast | safeCast | nullAssert | unit | copy

private def Action.tag : Action → UInt8
  | .invalid => 0
  | .typeTest => 1
  | .checkedCast => 2
  | .safeCast => 3
  | .nullAssert => 4
  | .unit => 5
  | .copy => 6

-- Tags from Kotlin/Native's IrTypeOperator protobuf enum.
-- @describe scalar
def run (input : Input) : Result :=
  match input.operation with
  | 1 => { action := Action.checkedCast.tag, runtimeCallCanThrow := 1 }
  | 3 => { action := Action.nullAssert.tag }
  | 4 => { action := Action.unit.tag }
  | 6 => { action := Action.safeCast.tag }
  | 7 => { action := Action.typeTest.tag, usesSubjectType := 1 }
  | 8 => { action := Action.typeTest.tag, usesSubjectType := 1, negatesResult := 1 }
  | 2 | 5 | 9 | 10 | 11 => { action := Action.copy.tag }
  | _ => { action := Action.invalid.tag }

theorem tokenUsesSubjectOnlyForTests (input : Input) :
    (run input).usesSubjectType = 1 ↔ (run input).action = Action.typeTest.tag := by
  unfold run
  split <;> decide

theorem onlyTypeTestsNegate (input : Input) :
    (run input).negatesResult = 1 → (run input).action = Action.typeTest.tag := by
  unfold run
  split <;> decide

theorem onlyCheckedCastHasThrowingRuntimeCall (input : Input) :
    (run input).runtimeCallCanThrow = 1 ↔ (run input).action = Action.checkedCast.tag := by
  unfold run
  split <;> decide

end ParserProofs.Runtime.KlibTypeOp
