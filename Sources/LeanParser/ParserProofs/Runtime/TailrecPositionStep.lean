namespace ParserProofs.Runtime.TailrecPositionStep

inductive ChildRole where
  | operand
  | result
  | returnValue
  | labeledReturnValue
  | nestedBody
  | tryBody

structure State where
  resultPosition : Bool
  nested : Bool
  inTry : Bool

def step (state : State) (role : ChildRole) (includeLabeledReturns : Bool) : State :=
  let canReturn := !state.nested && !state.inTry
  match role with
  | .operand => { state with resultPosition := false }
  | .result => state
  | .returnValue => { state with resultPosition := canReturn }
  | .labeledReturnValue => { state with resultPosition := canReturn && includeLabeledReturns }
  | .nestedBody => { state with resultPosition := false, nested := true }
  | .tryBody => { state with resultPosition := false, inTry := true }

theorem returnValue_isResult (state : State) (includeLabeledReturns : Bool) :
    (step state .returnValue includeLabeledReturns).resultPosition = true ↔
      state.nested = false ∧ state.inTry = false := by
  simp [step, Bool.and_eq_true]

theorem labeledReturnValue_isResult (state : State) (includeLabeledReturns : Bool) :
    (step state .labeledReturnValue includeLabeledReturns).resultPosition = true ↔
      (state.nested = false ∧ state.inTry = false) ∧ includeLabeledReturns = true := by
  simp [step, Bool.and_eq_true]

theorem nested_is_preserved (state : State) (role : ChildRole) (includeLabeledReturns : Bool)
    (h : state.nested = true) : (step state role includeLabeledReturns).nested = true := by
  cases role <;> simp [step, h]

theorem try_is_preserved (state : State) (role : ChildRole) (includeLabeledReturns : Bool)
    (h : state.inTry = true) : (step state role includeLabeledReturns).inTry = true := by
  cases role <;> simp [step, h]

structure Input where
  role : UInt8
  resultPosition : UInt8
  nested : UInt8
  inTry : UInt8
  includeLabeledReturns : UInt8

structure Result where
  resultPosition : UInt8
  nested : UInt8
  inTry : UInt8

private def decodeRole (role : UInt8) : ChildRole :=
  match role with
  | 1 => .result
  | 2 => .returnValue
  | 3 => .labeledReturnValue
  | 4 => .nestedBody
  | 5 => .tryBody
  | _ => .operand

-- @describe scalar
def run (input : Input) : Result :=
  let state : State := ⟨input.resultPosition != 0, input.nested != 0, input.inTry != 0⟩
  let child := step state (decodeRole input.role) (input.includeLabeledReturns != 0)
  ⟨if child.resultPosition then 1 else 0, if child.nested then 1 else 0, if child.inTry then 1 else 0⟩

end ParserProofs.Runtime.TailrecPositionStep
