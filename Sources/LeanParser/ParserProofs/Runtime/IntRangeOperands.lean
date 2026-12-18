namespace ParserProofs.Runtime.IntRangeOperands

inductive ExternalLink where
  | unread
  | other
  | builtin
  deriving DecidableEq

inductive Source where
  | rangeValue
  | operands
  | readExternalLink
  deriving DecidableEq

structure Input where
  hasResultClass : Bool
  lhsIsInt : Bool
  rhsIsInt : Bool
  hasCallee : Bool
  hasBuiltinSymbol : Bool
  externalLink : ExternalLink

structure Result where
  source : Source

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if !input.hasResultClass then .operands
   else if !input.lhsIsInt || !input.rhsIsInt then .rangeValue
   else if !input.hasCallee || input.hasBuiltinSymbol then .operands
   else match input.externalLink with
     | .unread => .readExternalLink
     | .builtin => .operands
     | .other => .rangeValue⟩

theorem useOperands_iff (input : Input) :
    (run input).source = .operands ↔
      input.hasResultClass = false ∨
        (input.lhsIsInt = true ∧ input.rhsIsInt = true ∧
          (input.hasCallee = false ∨ input.hasBuiltinSymbol = true ∨ input.externalLink = .builtin)) := by
  cases input with
  | mk r l rh c b e =>
    cases r <;> cases l <;> cases rh <;> cases c <;> cases b <;> cases e <;> decide

theorem readExternalLink_iff (input : Input) :
    (run input).source = .readExternalLink ↔
      input.hasResultClass = true ∧ input.lhsIsInt = true ∧ input.rhsIsInt = true ∧
        input.hasCallee = true ∧ input.hasBuiltinSymbol = false ∧ input.externalLink = .unread := by
  cases input with
  | mk r l rh c b e =>
    cases r <;> cases l <;> cases rh <;> cases c <;> cases b <;> cases e <;> decide

end ParserProofs.Runtime.IntRangeOperands
