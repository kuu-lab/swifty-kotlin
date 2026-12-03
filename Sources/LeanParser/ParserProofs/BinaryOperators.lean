set_option warningAsError true

namespace ParserProofs.BinaryOperators

inductive InputToken where
  | plus | minus | star | slash | percent | equalEqual | bangEqual | tripleEqual
  | notTripleEqual | lessThan | lessOrEqual | greaterThan | greaterOrEqual
  | ampAmp | barBar | questionColon | dotDot | dotDotLt | identifier | other | eof
  deriving DecidableEq

inductive IdentifierName where
  | none | downTo | step | other
  deriving DecidableEq

inductive BinaryOperator where
  | add | subtract | multiply | divide | modulo | equal | notEqual | identityEqual
  | notIdentityEqual | lessThan | lessOrEqual | greaterThan | greaterOrEqual
  | logicalAnd | logicalOr | elvis | rangeTo | rangeUntil | downTo | step
  | bitwiseAnd | bitwiseOr | bitwiseXor | shl | shr | ushr
  deriving DecidableEq

def inputFromCode : Nat → InputToken
  | 1 => .plus | 2 => .minus | 3 => .star | 4 => .slash | 5 => .percent
  | 6 => .equalEqual | 7 => .bangEqual | 8 => .tripleEqual | 9 => .notTripleEqual
  | 10 => .lessThan | 11 => .lessOrEqual | 12 => .greaterThan | 13 => .greaterOrEqual
  | 14 => .ampAmp | 15 => .barBar | 16 => .questionColon | 17 => .dotDot
  | 18 => .dotDotLt | 19 => .identifier | 20 => .eof | _ => .other

def identifierFromCode : Nat → IdentifierName
  | 1 => .downTo | 2 => .step | 3 => .other | _ => .none

def operatorCode : BinaryOperator → Nat
  | .add => 1 | .subtract => 2 | .multiply => 3 | .divide => 4 | .modulo => 5
  | .equal => 6 | .notEqual => 7 | .identityEqual => 8 | .notIdentityEqual => 9
  | .lessThan => 10 | .lessOrEqual => 11 | .greaterThan => 12 | .greaterOrEqual => 13
  | .logicalAnd => 14 | .logicalOr => 15 | .elvis => 16 | .rangeTo => 17
  | .rangeUntil => 18 | .downTo => 19 | .step => 20 | .bitwiseAnd => 21
  | .bitwiseOr => 22 | .bitwiseXor => 23 | .shl => 24 | .shr => 25 | .ushr => 26

def binaryOperator (token : InputToken) (identifier : IdentifierName) : Option BinaryOperator :=
  match token with
  | .plus => some .add
  | .minus => some .subtract
  | .star => some .multiply
  | .slash => some .divide
  | .percent => some .modulo
  | .equalEqual => some .equal
  | .bangEqual => some .notEqual
  | .tripleEqual => some .identityEqual
  | .notTripleEqual => some .notIdentityEqual
  | .lessThan => some .lessThan
  | .lessOrEqual => some .lessOrEqual
  | .greaterThan => some .greaterThan
  | .greaterOrEqual => some .greaterOrEqual
  | .ampAmp => some .logicalAnd
  | .barBar => some .logicalOr
  | .questionColon => some .elvis
  | .dotDot => some .rangeTo
  | .dotDotLt => some .rangeUntil
  | .identifier =>
    match identifier with
    | .downTo => some .downTo
    | .step => some .step
    | _ => none
  | _ => none

def precedence : BinaryOperator → Nat
  | .multiply | .divide | .modulo => 120
  | .add | .subtract => 110
  | .rangeTo | .rangeUntil => 100
  | .downTo | .step | .shl | .shr | .ushr | .bitwiseAnd | .bitwiseXor | .bitwiseOr => 95
  | .elvis => 90
  | .lessThan | .lessOrEqual | .greaterThan | .greaterOrEqual => 80
  | .equal | .notEqual | .identityEqual | .notIdentityEqual => 70
  | .logicalAnd => 60
  | .logicalOr => 50

def isRightAssociative : BinaryOperator → Bool
  | .elvis => true
  | _ => false

theorem symbolicOperatorsMatchLegacy :
    binaryOperator .plus .none = some .add ∧ binaryOperator .minus .none = some .subtract ∧
    binaryOperator .star .none = some .multiply ∧ binaryOperator .slash .none = some .divide ∧
    binaryOperator .percent .none = some .modulo ∧ binaryOperator .equalEqual .none = some .equal ∧
    binaryOperator .bangEqual .none = some .notEqual ∧ binaryOperator .tripleEqual .none = some .identityEqual ∧
    binaryOperator .notTripleEqual .none = some .notIdentityEqual ∧ binaryOperator .lessThan .none = some .lessThan ∧
    binaryOperator .lessOrEqual .none = some .lessOrEqual ∧ binaryOperator .greaterThan .none = some .greaterThan ∧
    binaryOperator .greaterOrEqual .none = some .greaterOrEqual ∧ binaryOperator .ampAmp .none = some .logicalAnd ∧
    binaryOperator .barBar .none = some .logicalOr ∧ binaryOperator .questionColon .none = some .elvis ∧
    binaryOperator .dotDot .none = some .rangeTo ∧ binaryOperator .dotDotLt .none = some .rangeUntil := by
  exact ⟨rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl⟩

theorem identifierOperatorsRequireExactNames :
    binaryOperator .identifier .downTo = some .downTo ∧
      binaryOperator .identifier .step = some .step ∧
      binaryOperator .identifier .other = none ∧
      binaryOperator .identifier .none = none := by
  exact ⟨rfl, rfl, rfl, rfl⟩

theorem nonOperatorsStop :
    binaryOperator .other .none = none ∧ binaryOperator .eof .none = none := by
  exact ⟨rfl, rfl⟩

theorem precedenceMatchesLegacyGroups :
    precedence .multiply = 120 ∧ precedence .divide = 120 ∧ precedence .modulo = 120 ∧
      precedence .add = 110 ∧ precedence .subtract = 110 ∧
      precedence .rangeTo = 100 ∧ precedence .rangeUntil = 100 ∧
      precedence .downTo = 95 ∧ precedence .step = 95 ∧ precedence .shl = 95 ∧
      precedence .elvis = 90 ∧ precedence .lessThan = 80 ∧ precedence .equal = 70 ∧
      precedence .logicalAnd = 60 ∧ precedence .logicalOr = 50 := by
  exact ⟨rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl⟩

theorem onlyElvisIsRightAssociative :
    isRightAssociative .elvis = true ∧ isRightAssociative .add = false ∧
      isRightAssociative .downTo = false ∧ isRightAssociative .logicalOr = false := by
  exact ⟨rfl, rfl, rfl, rfl⟩

end ParserProofs.BinaryOperators
