/-
Record-shaped independent scalar body selection for the generated word binding.
The word layout is versioned and exact: fixed function and signature masks,
parameter/name/flag tables, then fixed-width expression-node records. The Swift
encoder owns AST traversal; this module owns candidate selection.
-/
import ParserProofs.IndependentScalarExpressions

open ParserProofs.IndependentScalarExpressions

namespace ParserProofs.Runtime.IndependentScalarExpressions

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  eligible : UInt8
  expressions : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def natAt (words : Array UInt64) (index : Nat) : Nat :=
  (wordAt words index).toNat

private def bit (mask : UInt64) (bitMask : UInt64) : Bool :=
  (mask / bitMask) % 2 == 1

private def takeNatList (words : Array UInt64) (cursor count : Nat) : Option (List Nat × Nat) := do
  if cursor + count > words.size then none
  let mut values : Array Nat := #[]
  for index in [cursor:cursor + count] do
    values := values.push (natAt words index)
  some (values.toList, cursor + count)

private def takeBoolList (words : Array UInt64) (cursor count : Nat) : Option (List Bool × Nat) := do
  if cursor + count > words.size then none
  let mut values : Array Bool := #[]
  for index in [cursor:cursor + count] do
    let word := wordAt words index
    if word == 0 then
      values := values.push false
    else if word == 1 then
      values := values.push true
    else
      none
  some (values.toList, cursor + count)

private def bodyKind? (word : UInt64) : Option BodyKind :=
  if word == 0 then some .unit
  else if word == 1 then some .expr
  else if word == 2 then some .block
  else none

private def expressionForm? (word : UInt64) : Option ExpressionForm :=
  match word.toNat with
  | 0 => some .intLiteral
  | 1 => some .longLiteral
  | 2 => some .uintLiteral
  | 3 => some .ulongLiteral
  | 4 => some .floatLiteral
  | 5 => some .doubleLiteral
  | 6 => some .charLiteral
  | 7 => some .boolLiteral
  | 8 => some .stringLiteral
  | 9 => some .nameRef
  | 10 => some .localDecl
  | 11 => some .localAssign
  | 12 => some .returnExpr
  | 13 => some .blockExpr
  | 14 => some .unaryExpr
  | 15 => some .binary
  | 16 => some .ifExpr
  | 17 => some .unsupported
  | _ => none

private def nodeWidth : Nat := 6

private def decodeNode (words : Array UInt64) (offset : Nat) : Option ExpressionNode := do
  if offset + nodeWidth > words.size then none
  let some form := expressionForm? (wordAt words offset) | none
  let localFlags := wordAt words (offset + 4)
  let returnFlags := wordAt words (offset + 5)
  if localFlags >= 8 || returnFlags >= 4 then none
  some {
    form := form
    id := natAt words (offset + 1)
    name := natAt words (offset + 2)
    binaryOp := natAt words (offset + 3)
    delegated := bit localFlags 1
    lateinit := bit localFlags 2
    hasInitializer := bit localFlags 4
    hasReturnLabel := bit returnFlags 1
    hasReturnValue := bit returnFlags 2
  }

private def decode (words : Array UInt64) : Option Candidate := do
  if words.size < 7 then none
  if wordAt words 0 != 1 then none
  let functionMask := wordAt words 1
  let signatureMask := wordAt words 2
  if functionMask >= 128 || signatureMask >= 32 then none
  let some body := bodyKind? (wordAt words 3) | none
  let signatureValueParameterCount := natAt words 4
  let declaredValueParameterCount := natAt words 5
  let mut cursor := 6

  let parameterNameCount := natAt words cursor
  cursor := cursor + 1
  let some (parameterNames, afterParameterNames) := takeNatList words cursor parameterNameCount | none
  cursor := afterParameterNames

  if cursor >= words.size then none
  let scalarTypeCount := natAt words cursor
  cursor := cursor + 1
  let some (parameterTypesScalar, afterScalarTypes) := takeBoolList words cursor scalarTypeCount | none
  cursor := afterScalarTypes

  if cursor >= words.size then none
  let varargCount := natAt words cursor
  cursor := cursor + 1
  let some (varargFlags, afterVarargs) := takeBoolList words cursor varargCount | none
  cursor := afterVarargs

  if cursor >= words.size then none
  let defaultCount := natAt words cursor
  cursor := cursor + 1
  let some (defaultValueFlags, afterDefaults) := takeBoolList words cursor defaultCount | none
  cursor := afterDefaults

  if cursor >= words.size then none
  let nodeCount := natAt words cursor
  cursor := cursor + 1
  if cursor + nodeCount * nodeWidth != words.size then none
  let mut nodes : Array ExpressionNode := #[]
  for index in [:nodeCount] do
    let some node := decodeNode words (cursor + index * nodeWidth) | none
    nodes := nodes.push node

  some {
    function := {
      hasDeclaredReturnType := bit functionMask 1
      hasReceiverType := bit functionMask 2
      contextReceiversEmpty := bit functionMask 4
      typeParamsEmpty := bit functionMask 8
      isInline := bit functionMask 16
      isSuspend := bit functionMask 32
      annotationsEmpty := bit functionMask 64
      signaturePresent := bit signatureMask 1
      signatureTypeParametersEmpty := bit signatureMask 2
      signatureContextReceiversEmpty := bit signatureMask 4
      signatureReceiverAbsent := bit signatureMask 8
      returnTypeScalar := bit signatureMask 16
      parameterTypesScalar := parameterTypesScalar
      varargFlags := varargFlags
      defaultValueFlags := defaultValueFlags
      signatureValueParameterCount := signatureValueParameterCount
      declaredValueParameterCount := declaredValueParameterCount
      parameterNames := parameterNames
    }
    body := body
    nodes := nodes.toList
  }

def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, 0, #[]⟩
  | some candidate =>
    if ParserProofs.IndependentScalarExpressions.eligible candidate then
      ⟨1, 1, (selectedExpressions candidate).map UInt64.ofNat |>.toArray⟩
    else
      ⟨1, 0, #[]⟩

end ParserProofs.Runtime.IndependentScalarExpressions
