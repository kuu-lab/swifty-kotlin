set_option warningAsError true

/-!
# Implicit-member applicability probe argument classification

This module owns the deterministic choice of how the implicit-member
applicability probe obtains a non-lambda argument type. Swift remains
responsible for AST storage, type inference, diagnostic checkpoint/rollback,
and candidate mutation. The shapes transported across the bridge are syntactic
facts only; the policy that maps them to a type-acquisition method is defined
and proved here.
-/

namespace ParserProofs.ImplicitMemberProbe

inductive ExpressionKind where
  | other
  | intLiteral
  | longLiteral
  | uintLiteral
  | ulongLiteral
  | floatLiteral
  | doubleLiteral
  | charLiteral
  | nullLiteral
  | boolLiteral
  | stringLiteral
  | stringTemplate
  | nameRef
  | binary
  | unaryExpr
  deriving DecidableEq, Repr

inductive ProbeBinaryOperator where
  | notBinary
  | add
  | subtract
  | multiply
  | divide
  | modulo
  | equal
  | notEqual
  | identityEqual
  | notIdentityEqual
  | lessThan
  | lessOrEqual
  | greaterThan
  | greaterOrEqual
  | logicalAnd
  | logicalOr
  | elvis
  | rangeTo
  | rangeUntil
  | downTo
  | step
  | bitwiseAnd
  | bitwiseOr
  | bitwiseXor
  | shl
  | shr
  | ushr
  deriving DecidableEq, Repr

inductive ProbeUnaryOperator where
  | notUnary
  | logicalNot
  | unaryPlus
  | unaryMinus
  deriving DecidableEq, Repr

inductive AcquisitionMethod where
  | unavailable
  | inferLiteral
  | inferNameRefThenCompanion
  | stringType
  | booleanType
  | inferSignedIntegerUnary
  deriving DecidableEq, Repr

structure ArgumentShape where
  expressionKind : ExpressionKind
  binaryOperator : ProbeBinaryOperator
  unaryOperator : ProbeUnaryOperator
  unaryOperandKind : ExpressionKind
  deriving DecidableEq, Repr

def isDirectLiteralKind : ExpressionKind → Bool
  | .intLiteral | .longLiteral | .uintLiteral | .ulongLiteral
  | .floatLiteral | .doubleLiteral | .charLiteral | .nullLiteral
  | .boolLiteral | .stringLiteral => true
  | _ => false

def isBooleanBinaryOperator : ProbeBinaryOperator → Bool
  | .equal | .notEqual | .identityEqual | .notIdentityEqual
  | .lessThan | .lessOrEqual | .greaterThan | .greaterOrEqual
  | .logicalAnd | .logicalOr => true
  | _ => false

def isSignedUnaryOperator : ProbeUnaryOperator → Bool
  | .unaryPlus | .unaryMinus => true
  | _ => false

def acquisitionMethod (shape : ArgumentShape) : AcquisitionMethod :=
  if isDirectLiteralKind shape.expressionKind then
    .inferLiteral
  else
    match shape.expressionKind with
    | .nameRef => .inferNameRefThenCompanion
    | .stringTemplate => .stringType
    | .binary =>
        if isBooleanBinaryOperator shape.binaryOperator then
          .booleanType
        else
          .unavailable
    | .unaryExpr =>
        if isSignedUnaryOperator shape.unaryOperator &&
            shape.unaryOperandKind == .intLiteral then
          .inferSignedIntegerUnary
        else
          .unavailable
    | _ => .unavailable

/-- The batch contract is deliberately recursive rather than a direct `map`
application so the input-order preservation theorem below has content. -/
def methodsForShapes : List ArgumentShape → List AcquisitionMethod
  | [] => []
  | shape :: rest => acquisitionMethod shape :: methodsForShapes rest

def expressionKindToUInt64 : ExpressionKind → UInt64
  | .other => 0
  | .intLiteral => 1
  | .longLiteral => 2
  | .uintLiteral => 3
  | .ulongLiteral => 4
  | .floatLiteral => 5
  | .doubleLiteral => 6
  | .charLiteral => 7
  | .nullLiteral => 8
  | .boolLiteral => 9
  | .stringLiteral => 10
  | .stringTemplate => 11
  | .nameRef => 12
  | .binary => 13
  | .unaryExpr => 14

def expressionKindFromUInt64 (tag : UInt64) : ExpressionKind :=
  match tag.toNat with
  | 1 => .intLiteral
  | 2 => .longLiteral
  | 3 => .uintLiteral
  | 4 => .ulongLiteral
  | 5 => .floatLiteral
  | 6 => .doubleLiteral
  | 7 => .charLiteral
  | 8 => .nullLiteral
  | 9 => .boolLiteral
  | 10 => .stringLiteral
  | 11 => .stringTemplate
  | 12 => .nameRef
  | 13 => .binary
  | 14 => .unaryExpr
  | _ => .other

def binaryOperatorToUInt64 : ProbeBinaryOperator → UInt64
  | .notBinary => 0
  | .add => 1
  | .subtract => 2
  | .multiply => 3
  | .divide => 4
  | .modulo => 5
  | .equal => 6
  | .notEqual => 7
  | .identityEqual => 8
  | .notIdentityEqual => 9
  | .lessThan => 10
  | .lessOrEqual => 11
  | .greaterThan => 12
  | .greaterOrEqual => 13
  | .logicalAnd => 14
  | .logicalOr => 15
  | .elvis => 16
  | .rangeTo => 17
  | .rangeUntil => 18
  | .downTo => 19
  | .step => 20
  | .bitwiseAnd => 21
  | .bitwiseOr => 22
  | .bitwiseXor => 23
  | .shl => 24
  | .shr => 25
  | .ushr => 26

def binaryOperatorFromUInt64 (tag : UInt64) : ProbeBinaryOperator :=
  match tag.toNat with
  | 1 => .add
  | 2 => .subtract
  | 3 => .multiply
  | 4 => .divide
  | 5 => .modulo
  | 6 => .equal
  | 7 => .notEqual
  | 8 => .identityEqual
  | 9 => .notIdentityEqual
  | 10 => .lessThan
  | 11 => .lessOrEqual
  | 12 => .greaterThan
  | 13 => .greaterOrEqual
  | 14 => .logicalAnd
  | 15 => .logicalOr
  | 16 => .elvis
  | 17 => .rangeTo
  | 18 => .rangeUntil
  | 19 => .downTo
  | 20 => .step
  | 21 => .bitwiseAnd
  | 22 => .bitwiseOr
  | 23 => .bitwiseXor
  | 24 => .shl
  | 25 => .shr
  | 26 => .ushr
  | _ => .notBinary

def unaryOperatorToUInt64 : ProbeUnaryOperator → UInt64
  | .notUnary => 0
  | .logicalNot => 1
  | .unaryPlus => 2
  | .unaryMinus => 3

def unaryOperatorFromUInt64 (tag : UInt64) : ProbeUnaryOperator :=
  match tag.toNat with
  | 1 => .logicalNot
  | 2 => .unaryPlus
  | 3 => .unaryMinus
  | _ => .notUnary

def acquisitionMethodToUInt64 : AcquisitionMethod → UInt64
  | .unavailable => 0
  | .inferLiteral => 1
  | .inferNameRefThenCompanion => 2
  | .stringType => 3
  | .booleanType => 4
  | .inferSignedIntegerUnary => 5

theorem decode_encode_expression_kind (kind : ExpressionKind) :
    expressionKindFromUInt64 (expressionKindToUInt64 kind) = kind := by
  cases kind <;> native_decide

theorem decode_encode_binary_operator (operator : ProbeBinaryOperator) :
    binaryOperatorFromUInt64 (binaryOperatorToUInt64 operator) = operator := by
  cases operator <;> native_decide

theorem decode_encode_unary_operator (operator : ProbeUnaryOperator) :
    unaryOperatorFromUInt64 (unaryOperatorToUInt64 operator) = operator := by
  cases operator <;> native_decide

theorem direct_literal_infers_expression (shape : ArgumentShape)
    (literal : isDirectLiteralKind shape.expressionKind = true) :
    acquisitionMethod shape = .inferLiteral := by
  simp [acquisitionMethod, literal]

theorem name_ref_infers_then_companion_retypes
    (binaryOperator : ProbeBinaryOperator) (unaryOperator : ProbeUnaryOperator)
    (unaryOperandKind : ExpressionKind) :
    acquisitionMethod ⟨.nameRef, binaryOperator, unaryOperator, unaryOperandKind⟩ =
      .inferNameRefThenCompanion := rfl

theorem string_template_uses_string_type
    (binaryOperator : ProbeBinaryOperator) (unaryOperator : ProbeUnaryOperator)
    (unaryOperandKind : ExpressionKind) :
    acquisitionMethod ⟨.stringTemplate, binaryOperator, unaryOperator, unaryOperandKind⟩ =
      .stringType := rfl

theorem boolean_binary_uses_boolean_type (operator : ProbeBinaryOperator)
    (unaryOperator : ProbeUnaryOperator) (unaryOperandKind : ExpressionKind)
    (booleanOperator : isBooleanBinaryOperator operator = true) :
    acquisitionMethod ⟨.binary, operator, unaryOperator, unaryOperandKind⟩ = .booleanType := by
  simp [acquisitionMethod, isDirectLiteralKind, booleanOperator]

theorem non_boolean_binary_has_no_probe_type (operator : ProbeBinaryOperator)
    (unaryOperator : ProbeUnaryOperator) (unaryOperandKind : ExpressionKind)
    (booleanOperator : isBooleanBinaryOperator operator = false) :
    acquisitionMethod ⟨.binary, operator, unaryOperator, unaryOperandKind⟩ = .unavailable := by
  simp [acquisitionMethod, isDirectLiteralKind, booleanOperator]

theorem signed_integer_unary_infers_expression (operator : ProbeUnaryOperator)
    (binaryOperator : ProbeBinaryOperator)
    (signed : isSignedUnaryOperator operator = true) :
    acquisitionMethod ⟨.unaryExpr, binaryOperator, operator, .intLiteral⟩ =
      .inferSignedIntegerUnary := by
  simp [acquisitionMethod, isDirectLiteralKind, signed]

theorem non_int_signed_unary_has_no_probe_type (operator : ProbeUnaryOperator)
    (binaryOperator : ProbeBinaryOperator) (operandKind : ExpressionKind)
    (signed : isSignedUnaryOperator operator = true)
    (notInt : operandKind ≠ .intLiteral) :
    acquisitionMethod ⟨.unaryExpr, binaryOperator, operator, operandKind⟩ = .unavailable := by
  simp [acquisitionMethod, isDirectLiteralKind, signed, notInt]

theorem unary_not_has_no_probe_type (binaryOperator : ProbeBinaryOperator)
    (operandKind : ExpressionKind) :
    acquisitionMethod ⟨.unaryExpr, binaryOperator, .logicalNot, operandKind⟩ = .unavailable := by
  simp [acquisitionMethod, isDirectLiteralKind, isSignedUnaryOperator]

theorem batch_methods_are_per_shape_in_input_order (shapes : List ArgumentShape) :
    methodsForShapes shapes = shapes.map acquisitionMethod := by
  induction shapes with
  | nil => rfl
  | cons shape rest inductionHypothesis =>
      simp [methodsForShapes, inductionHypothesis]

theorem batch_methods_preserve_length (shapes : List ArgumentShape) :
    (methodsForShapes shapes).length = shapes.length := by
  rw [batch_methods_are_per_shape_in_input_order, List.length_map]

theorem boolean_binary_operator_set_instance :
    isBooleanBinaryOperator .equal = true ∧
      isBooleanBinaryOperator .notEqual = true ∧
      isBooleanBinaryOperator .identityEqual = true ∧
      isBooleanBinaryOperator .notIdentityEqual = true ∧
      isBooleanBinaryOperator .lessThan = true ∧
      isBooleanBinaryOperator .lessOrEqual = true ∧
      isBooleanBinaryOperator .greaterThan = true ∧
      isBooleanBinaryOperator .greaterOrEqual = true ∧
      isBooleanBinaryOperator .logicalAnd = true ∧
      isBooleanBinaryOperator .logicalOr = true ∧
      isBooleanBinaryOperator .add = false ∧
      isBooleanBinaryOperator .elvis = false := by
  native_decide

end ParserProofs.ImplicitMemberProbe
