namespace ParserProofs.Runtime.DiagnosticOverflow

inductive Action where
  | create
  | discard
  | promote
  deriving DecidableEq

def decideAction (hasNotice noticeIsError droppedIsError : Bool) : Action :=
  match hasNotice, noticeIsError, droppedIsError with
  | false, _, _ => .create
  | true, false, true => .promote
  | _, _, _ => .discard

theorem create_iff (hasNotice noticeIsError droppedIsError : Bool) :
    decideAction hasNotice noticeIsError droppedIsError = .create ↔ hasNotice = false := by
  cases hasNotice <;> cases noticeIsError <;> cases droppedIsError <;> decide

theorem discard_iff (hasNotice noticeIsError droppedIsError : Bool) :
    decideAction hasNotice noticeIsError droppedIsError = .discard ↔
      hasNotice = true ∧ (noticeIsError = true ∨ droppedIsError = false) := by
  cases hasNotice <;> cases noticeIsError <;> cases droppedIsError <;> decide

theorem promote_iff (hasNotice noticeIsError droppedIsError : Bool) :
    decideAction hasNotice noticeIsError droppedIsError = .promote ↔
      hasNotice = true ∧ noticeIsError = false ∧ droppedIsError = true := by
  cases hasNotice <;> cases noticeIsError <;> cases droppedIsError <;> decide

structure Input where
  hasNotice : UInt8
  noticeIsError : UInt8
  droppedIsError : UInt8

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match decideAction (input.hasNotice != 0) (input.noticeIsError != 0) (input.droppedIsError != 0) with
  | .create => ⟨0⟩
  | .discard => ⟨1⟩
  | .promote => ⟨2⟩

end ParserProofs.Runtime.DiagnosticOverflow
