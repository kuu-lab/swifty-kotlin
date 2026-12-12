namespace ParserProofs.Runtime.IntRangeOperands

structure Input where
  hasResultClass : UInt8
  lhsIsInt : UInt8
  rhsIsInt : UInt8
  hasCallee : UInt8
  hasBuiltinSymbol : UInt8
  externalLink : UInt8

structure Result where
  source : UInt8

private def rangeValue : UInt8 := 0
private def operands : UInt8 := 1
private def readExternalLink : UInt8 := 2

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if input.hasResultClass = 0 then operands
   else if input.lhsIsInt = 0 ∨ input.rhsIsInt = 0 then rangeValue
   else if input.hasCallee = 0 ∨ input.hasBuiltinSymbol ≠ 0 then operands
   else if input.externalLink = 0 then readExternalLink
   else if input.externalLink = 2 then operands
   else rangeValue⟩

theorem useOperands_iff (input : Input) :
    (run input).source = operands ↔
      input.hasResultClass = 0 ∨
        (input.lhsIsInt ≠ 0 ∧ input.rhsIsInt ≠ 0 ∧
          (input.hasCallee = 0 ∨ input.hasBuiltinSymbol ≠ 0 ∨ input.externalLink = 2)) := by
  by_cases resultClass : input.hasResultClass = 0 <;>
    by_cases lhs : input.lhsIsInt = 0 <;>
    by_cases rhs : input.rhsIsInt = 0 <;>
    by_cases callee : input.hasCallee = 0 <;>
    by_cases builtin : input.hasBuiltinSymbol = 0 <;>
    by_cases unread : input.externalLink = 0 <;>
    by_cases runtime : input.externalLink = 2 <;>
    simp_all [run, rangeValue, operands, readExternalLink]

theorem readExternalLink_iff (input : Input) :
    (run input).source = readExternalLink ↔
      input.hasResultClass ≠ 0 ∧ input.lhsIsInt ≠ 0 ∧ input.rhsIsInt ≠ 0 ∧
        input.hasCallee ≠ 0 ∧ input.hasBuiltinSymbol = 0 ∧ input.externalLink = 0 := by
  unfold run
  split <;> rename_i h₁
  · simp [h₁, operands, readExternalLink]
  split <;> rename_i h₂
  · rcases h₂ with h | h <;> simp [h, rangeValue, readExternalLink]
  split <;> rename_i h₃
  · rcases h₃ with h | h <;> simp [h, operands, readExternalLink]
  · simp only [not_or] at h₂ h₃
    have builtin : input.hasBuiltinSymbol = 0 := Decidable.byContradiction h₃.2
    by_cases unread : input.externalLink = 0 <;>
      by_cases runtime : input.externalLink = 2 <;>
      simp [h₁, h₂, h₃, builtin, unread, runtime, operands, rangeValue, readExternalLink]

end ParserProofs.Runtime.IntRangeOperands
