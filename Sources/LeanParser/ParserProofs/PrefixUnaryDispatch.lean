/-!
KUU-4781: Lean port of the prefix-unary dispatcher.

Input token words use these bits:
- 0 `@`, 1 `!!`, 2 `!`, 3 `-`, 4 `+`, 5 `++`, 6 `--`
- 7 `is`, 8 `in` (used for the following-token lookahead)
- 9 integer literal text that is exactly the `Int32.min` operand

The result is one dispatch action. Operand parsing, numeric AST construction,
annotations, and increment/decrement desugaring remain in Swift.
-/
namespace ParserProofs

def puBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def puAt (w : Nat) : Bool := puBit w 0
def puBangBang (w : Nat) : Bool := puBit w 1
def puBang (w : Nat) : Bool := puBit w 2
def puMinus (w : Nat) : Bool := puBit w 3
def puPlus (w : Nat) : Bool := puBit w 4
def puPlusPlus (w : Nat) : Bool := puBit w 5
def puMinusMinus (w : Nat) : Bool := puBit w 6
def puIs (w : Nat) : Bool := puBit w 7
def puIn (w : Nat) : Bool := puBit w 8
def puIntMinOperand (w : Nat) : Bool := puBit w 9

def puActionPostfixOrPrimary : Nat := 0
def puActionAnnotated : Nat := 1
def puActionDoubleNot : Nat := 2
def puActionLogicalNot : Nat := 3
def puActionNegativeIntMin : Nat := 4
def puActionUnaryMinus : Nat := 5
def puActionUnaryPlus : Nat := 6
def puActionPrefixMutation : Nat := 7

/-- Priority-ordered prefix-unary dispatch. -/
def puDispatch (current next : Nat) : Nat :=
  if puAt current then puActionAnnotated
  else if puBangBang current then puActionDoubleNot
  else if puBang current then
    if puIs next || puIn next then puActionPostfixOrPrimary else puActionLogicalNot
  else if puMinus current then
    if puIntMinOperand next then puActionNegativeIntMin else puActionUnaryMinus
  else if puPlus current then puActionUnaryPlus
  else if puPlusPlus current || puMinusMinus current then puActionPrefixMutation
  else puActionPostfixOrPrimary

/-- Number of operator/literal tokens the selected prefix form owns before
    operand parsing. `prefixMutation` is speculative in Swift and may consume
    zero tokens when it falls back to postfix/primary parsing. -/
def puOwnedTokenCount (action : Nat) : Nat :=
  if action == puActionNegativeIntMin then 2
  else if action == puActionAnnotated || action == puActionDoubleNot ||
      action == puActionLogicalNot || action == puActionUnaryMinus ||
      action == puActionUnaryPlus then 1
  else 0

theorem pu_bangbang_priority :
    puDispatch 2 0 = puActionDoubleNot := by
  native_decide

theorem pu_bang_before_is_is_not_prefix (next : Nat) (h : puIs next) :
    puDispatch 4 next = puActionPostfixOrPrimary := by
  have hAt : puAt 4 = false := by native_decide
  have hBangBang : puBangBang 4 = false := by native_decide
  have hBang : puBang 4 = true := by native_decide
  simp [puDispatch, hAt, hBangBang, hBang, h]

theorem pu_minus_intmin_priority :
    puDispatch 8 (2 ^ 9) = puActionNegativeIntMin := by
  native_decide

theorem pu_owned_count_nonnegative (action : Nat) :
    0 ≤ puOwnedTokenCount action := by
  omega

end ParserProofs
