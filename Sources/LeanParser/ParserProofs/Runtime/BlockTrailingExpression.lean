namespace ParserProofs.Runtime.BlockTrailingExpression

inductive Tail where
  | missing | statement | expression
  deriving DecidableEq

def classify : UInt8 → Tail
  | 1 => .expression
  | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 => .statement
  | _ => .missing

structure Input where
  kind : UInt8

structure Result where
  hasTrailingExpression : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if classify input.kind = .expression then 1 else 0⟩

theorem missing_has_no_trailing_expression : (run ⟨0⟩).hasTrailingExpression = 0 := by decide

theorem other_is_trailing_expression : (run ⟨1⟩).hasTrailingExpression = 1 := by decide

theorem declarations_and_assignments_are_statements :
    [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13].all (fun kind => decide (classify kind = .statement)) = true := by
  decide

end ParserProofs.Runtime.BlockTrailingExpression
