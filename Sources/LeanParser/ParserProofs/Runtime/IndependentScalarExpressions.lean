/-
Graph-shaped independent scalar body selection for the generated word binding.
The word layout is versioned and exact: fixed function and signature masks,
parameter/name/flag tables, root indexes, then variable-width expression-node
records containing child indexes. Swift owns only serialization; this module
owns graph traversal, candidate selection, and the local-reference closure.
-/
import ParserProofs.IndependentScalarExpressions
import ParserProofs.Runtime.WordReader

open ParserProofs.IndependentScalarExpressions

namespace ParserProofs.Runtime.IndependentScalarExpressions

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  eligible : UInt8
  expressions : Array UInt64

open ParserProofs.Runtime.WordReader (Reader word nat counted times decodeAll)

private def bit (mask : UInt64) (bitMask : UInt64) : Bool :=
  (mask / bitMask) % 2 == 1

private def flag : Reader Bool := do
  match ← word with
  | 0 => return false
  | 1 => return true
  | _ => failure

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

private def readNode : Reader ExpressionNode := do
  let some form := expressionForm? (← word) | failure
  let id ← nat
  let name ← nat
  let binaryOp ← nat
  let localFlags ← word
  let returnFlags ← word
  if localFlags >= 8 || returnFlags >= 4 then failure
  let children ← counted nat
  return {
    form := form
    id := id
    name := name
    binaryOp := binaryOp
    delegated := bit localFlags 1
    lateinit := bit localFlags 2
    hasInitializer := bit localFlags 4
    hasReturnLabel := bit returnFlags 1
    hasReturnValue := bit returnFlags 2
    children := children
  }

private def readCandidate : Reader (Nat × Candidate) := do
  if (← word) != 2 then failure
  let functionMask ← word
  let signatureMask ← word
  if functionMask >= 128 || signatureMask >= 32 then failure
  let some body := bodyKind? (← word) | failure
  let signatureValueParameterCount ← nat
  let declaredValueParameterCount ← nat
  let parameterNames ← counted nat
  let parameterTypesScalar ← counted flag
  let varargFlags ← counted flag
  let defaultValueFlags ← counted flag
  let rootIndexes ← counted nat
  let nodeCount ← nat
  let nodes ← times nodeCount readNode
  return (nodeCount, {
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
    rootIndexes := rootIndexes
    nodes := nodes
  })

private def decode (words : Array UInt64) : Option Candidate := do
  let (nodeCount, candidate) ← decodeAll readCandidate words
  if candidate.rootIndexes.any (fun index => index >= nodeCount) then none
  if candidate.nodes.any (fun node => node.children.any fun child => child >= nodeCount) then none
  some candidate

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, 0, #[]⟩
  | some candidate =>
    if ParserProofs.IndependentScalarExpressions.eligible candidate then
      ⟨1, 1, (selectedExpressions candidate).map UInt64.ofNat |>.toArray⟩
    else
      ⟨1, 0, #[]⟩

end ParserProofs.Runtime.IndependentScalarExpressions
