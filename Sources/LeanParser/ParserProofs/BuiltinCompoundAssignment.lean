namespace ParserProofs.BuiltinCompoundAssignment

inductive Operation where
  | add | subtract | otherArithmetic | nonArithmetic
  deriving DecidableEq

inductive Operand where
  | other | int | otherNumeric | unsignedNumeric
  | char | nullableChar | string | nullableString | normalizedString | nothing
  deriving DecidableEq

inductive Availability where
  | unavailable | allowed | invalidChar
  deriving DecidableEq

private def involvesChar (lhs rhs : Operand) : Bool :=
  lhs == .char || lhs == .nullableChar || rhs == .char || rhs == .nullableChar

private def isArithmeticOperand : Operand → Bool
  | .int | .otherNumeric | .unsignedNumeric | .char => true
  | _ => false

def invalidCharArithmetic (op : Operation) (lhs rhs : Operand) : Bool :=
  involvesChar lhs rhs &&
    match op with
    | .add =>
      !(lhs == .char && (rhs == .int || rhs == .nothing || rhs == .string))
        && lhs != .string && lhs != .nullableString
    | .subtract => !(lhs == .char && (rhs == .int || rhs == .char))
    | .otherArithmetic => true
    | .nonArithmetic => false

def availability (op : Operation) (lhs rhs : Operand) (rhsApproximated : Bool) : Availability :=
  let charOffset := op == .add || op == .subtract
  if op == .nonArithmetic then .unavailable
  else if (lhs == .char && charOffset && rhs != .int) || invalidCharArithmetic op lhs rhs then
    .invalidChar
  else if op == .add && (lhs == .string || lhs == .nullableString || lhs == .normalizedString) then
    .allowed
  else if lhs == .char then
    if charOffset && rhs == .int then .allowed else .unavailable
  else if rhsApproximated && ((lhs == .unsignedNumeric) != (rhs == .unsignedNumeric)) then
    .unavailable
  else if isArithmeticOperand lhs && isArithmeticOperand rhs then
    .allowed
  else .unavailable

theorem charAssignmentOnlyWithIntOffset (op : Operation) (rhs : Operand) (approximated : Bool) :
    availability op .char rhs approximated = .allowed ↔
      (op = .add ∨ op = .subtract) ∧ rhs = .int := by
  cases op <;> cases rhs <;> cases approximated <;> decide

theorem nullableStringAddition (rhs : Operand) (approximated : Bool) :
    availability .add .nullableString rhs approximated = .allowed := by
  cases rhs <;> rfl

theorem unsignedUpperBoundRequiresUnsignedReceiver (op : Operation) (lhs : Operand)
    (notUnsigned : lhs ≠ .unsignedNumeric)
    (numeric : isArithmeticOperand lhs = true) :
    availability op lhs .unsignedNumeric true ≠ .allowed := by
  cases op <;> cases lhs <;> simp_all [isArithmeticOperand] <;> decide

theorem charDifferenceDoesNotWriteBack (approximated : Bool) :
    invalidCharArithmetic .subtract .char .char = false ∧
    availability .subtract .char .char approximated = .invalidChar := by
  exact ⟨rfl, rfl⟩

end ParserProofs.BuiltinCompoundAssignment
