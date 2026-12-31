import ParserProofs.LambdaAndDestructuring
import ParserProofs.LambdaParameters
import ParserProofs.Runtime.TypeArgumentScans
import ParserProofs.Runtime.BlockTrailingExpression

set_option warningAsError true

namespace ParserProofs.Runtime.LambdaArrowSelectionFFI

open ParserProofs.LambdaArrowSelection
open TypeArguments.FFI

@[extern "kswiftk_lean_lambda_arrow_prefix_valid"]
opaque prefixValid (context endIndex : USize) : UInt8

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.LambdaArrowSelectionFFI.lambdaArrowSelectionFrom TypeArguments.FFI.readToken ParserProofs.Runtime.LambdaArrowSelectionFFI.prefixValid
@[export kswiftk_lean_lambda_arrow_selection]
def lambdaArrowSelectionFrom (context count : USize) : UInt64 :=
  let input := callbackInput context count
  let valid := fun endIndex => prefixValid context (USize.ofNat endIndex) != 0
  match lambdaArrowIndex input valid with
  | none => 0
  | some index => UInt64.ofNat (index + 1)

end ParserProofs.Runtime.LambdaArrowSelectionFFI

/-
Record-shaped lambda body block action for the generated word binding.
-/


namespace ParserProofs.Runtime.LambdaBodyPlanBlock

structure Input where
  rangeCount : UInt64
  statementCount : UInt64
  lastKind : UInt8
  firstRangeAtZero : UInt8
  firstPlainExpression : UInt8

structure Result where
  action : UInt8
  hasTrailingExpression : Bool

private def encodeAction : ParserProofs.LambdaBodyPlan.BlockAction → UInt64
  | .rejectWithoutRollback => 1
  | .rollbackAndReject => 2
  | .adoptExpression => 3
  | .adoptBlock => 4

-- @describe word ParserProofs.Runtime.LambdaBodyPlanBlock.run
def run (input : Input) : Result :=
  let tail := BlockTrailingExpression.classify input.lastKind
  -- Only a single range can use the statement kind to change block adoption.
  let action := ParserProofs.LambdaBodyPlan.blockAction
    input.rangeCount.toNat input.statementCount.toNat
    (decide (tail = .statement)) (input.firstRangeAtZero != 0) (input.firstPlainExpression != 0)
  ⟨(encodeAction action).toUInt8, decide (tail = .expression)⟩

end ParserProofs.Runtime.LambdaBodyPlanBlock

/-
Record-shaped lambda body statement probe plan for the generated scan binding.
-/


namespace ParserProofs.Runtime.LambdaBodyPlanStatement

structure Input where
  bytes : ByteArray

structure Result where
  output : Array UInt64

private def encodeProbe : ParserProofs.LambdaBodyPlan.Probe → UInt64
  | .localFun => 1 | .localDecl => 2 | .valVarRecovery => 3
  | .localAssign => 4 | .nominalDecl => 5 | .expression => 6

private def encodeBool : Bool → UInt64
  | true => 1 | false => 0

-- @describe word ParserProofs.Runtime.LambdaBodyPlanStatement.run
def run (input : Input) : Result :=
  let first : UInt8 := (input.bytes[0]?).getD 0
  let startsValVar := first != 0
  let steps := ParserProofs.LambdaBodyPlan.statementProbePlan startsValVar
  let encoded := [UInt64.ofNat steps.length] ++ steps.flatMap fun step =>
    [encodeProbe step.probe, encodeBool step.rollbackBeforeProbe,
     encodeBool step.requiresDiagnosticsChanged, encodeBool step.rejectOnFailure,
     encodeBool step.isPlainExpressionParse]
  ⟨encoded.toArray⟩

end ParserProofs.Runtime.LambdaBodyPlanStatement

/-
Record-shaped lambda body statement range scan for the generated scan binding.
-/


namespace ParserProofs.Runtime.LambdaBodyRanges

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

-- @describe word ParserProofs.Runtime.LambdaBodyRanges.run
def run (input : Input) : Result :=
  let ranges := ParserProofs.lbScan (input.words.toList.map fun w => w.toNat)
  let encoded := [UInt64.ofNat ranges.length] ++ ranges.flatMap fun (s, e) =>
    [UInt64.ofNat s, UInt64.ofNat e]
  ⟨encoded.toArray⟩

end ParserProofs.Runtime.LambdaBodyRanges

/-
Record-shaped lambda destructuring entry scan for the generated scan binding.
-/


namespace ParserProofs.Runtime.LambdaDestructuring

open ParserProofs.LambdaDestructuring

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

private def ldClsOfNat : Nat → LDCls
  | 0 => .comma
  | 1 => .assign
  | 2 => .valKw
  | 3 => .varKw
  | 4 => .lparen
  | 5 => .rparen
  | 6 => .lbracket
  | 7 => .rbracket
  | 8 => .lbrace
  | 9 => .rbrace
  | 10 => .lessThan
  | 11 => .greaterThan
  | 12 => .at
  | 13 => .colon
  | 14 => .templateExprStart
  | 15 => .templateExprEnd
  | _ => .other

/-- Input layout replicated from the legacy FFI:
    [0]            token count n
    [1 + i]        token i: class in low 5 bits, hasText in bit 5
    [1 + n + i]    annotation end for position i: 0 = none, else next + 1
    [1 + 2n + s*(n+1) + e]  typeWellFormed bit for range (s, e), e ≤ n -/
private def ldDecode (values : Array UInt64) : Option (List LDToken × LDOracles) :=
  if values.size < 1 then none
  else
    let n := (values.getD 0 0).toNat
    if values.size != 1 + n + n + n * (n + 1) then none
    else
      let tokens := (List.range n).map fun i =>
        let word := (values.getD (1 + i) 0).toNat
        ⟨ldClsOfNat (word &&& 31), (word >>> 5) &&& 1 == 1⟩
      let oracles : LDOracles := {
        annotationEnd := fun _ idx =>
          if idx < n then
            let raw := (values.getD (1 + n + idx) 0).toNat
            if raw == 0 then none else some (raw - 1)
          else none
        typeWellFormed := fun _ s e =>
          if s < n && e ≤ n then (values.getD (1 + 2 * n + s * (n + 1) + e) 0) != 0 else false
      }
      some (tokens, oracles)

/-- Output: [valid, entryCount, then per entry 4 words:
    nameIdx, hasValVar, mutable, propertyIdx + 1 (0 = none)]. -/
-- @describe word ParserProofs.Runtime.LambdaDestructuring.run
def run (input : Input) : Result :=
  match ldDecode input.words with
  | none => ⟨#[0, 0]⟩
  | some (tokens, oracles) =>
    let n := tokens.length
    let valid := ldIsEntries tokens oracles (2 * (n + 2))
    let entries := ldParseEntries tokens
    let out : List UInt64 := [if valid then 1 else 0, UInt64.ofNat entries.length] ++ entries.flatMap fun entry =>
      [ UInt64.ofNat entry.nameIndex
      , if entry.hasValVar then 1 else 0
      , if entry.mutable then 1 else 0
      , match entry.propertyIndex with
        | some p => UInt64.ofNat (p + 1)
        | none => 0
      ]
    ⟨out.toArray⟩

end ParserProofs.Runtime.LambdaDestructuring

/-
Record-shaped lambda destructuring close-index scan for the generated scan binding.
-/



namespace ParserProofs.Runtime.LambdaDestructuringClose

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

private def convertKind : TypeArguments.FFI.Kind → ParserProofs.LocalDestructuring.Kind
  | .openParen => .openParen
  | .closeParen => .closeParen
  | .openBracket => .openBracket
  | .closeBracket => .closeBracket
  | .openBrace => .openBrace
  | .closeBrace => .closeBrace
  | .openAngle => .openAngle
  | .closeAngle => .closeAngle
  | _ => .other

-- @describe word ParserProofs.Runtime.LambdaDestructuringClose.run
def run (input : Input) : Result :=
  if input.words.size < 1 then
    ⟨#[0]⟩
  else
    let count := (inputAt input.words 0).toNat
    if input.words.size != 1 + count then
      ⟨#[0]⟩
    else
      let kinds := (List.range count).map fun index =>
        convertKind (TypeArguments.FFI.decodeKind (inputAt input.words (1 + index)).toUInt8)
      let scanInput : ParserProofs.LocalDestructuring.Input :=
        ⟨count, fun index => kinds.getD index .other⟩
      let result : UInt64 := match ParserProofs.LambdaDestructuringClose.closeIndex scanInput with
        | some index => UInt64.ofNat (index + 1)
        | none => 0
      ⟨#[result]⟩

end ParserProofs.Runtime.LambdaDestructuringClose

/-
Record-shaped lambda parameter segment scan for the generated scan binding.
-/


namespace ParserProofs.Runtime.LambdaParamSegment

open ParserProofs.LambdaParamSegment

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

private def lpsClsOfNat : Nat → LPSCls
  | 0 => .comma
  | 1 => .assign
  | 2 => .valKw
  | 3 => .varKw
  | 4 => .lparen
  | 5 => .rparen
  | 6 => .lbracket
  | 7 => .rbracket
  | 8 => .lbrace
  | 9 => .rbrace
  | 10 => .lessThan
  | 11 => .greaterThan
  | 12 => .at
  | 13 => .colon
  | 14 => .templateExprStart
  | 15 => .templateExprEnd
  | _ => .other

/-- Input layout replicated from the legacy FFI:
    [0]         token count n
    [1 + i]     token i: class in low 5 bits, hasText in bit 5
    [1 + n + i] annotation end for position i: 0 = none, else next + 1 -/
private def lpsDecode (values : Array UInt64) : Option (List LPSToken × LPSOracles) :=
  if values.size < 1 then none
  else
    let n := (values.getD 0 0).toNat
    if values.size != 1 + n + n then none
    else
      let tokens := (List.range n).map fun i =>
        let word := (values.getD (1 + i) 0).toNat
        ⟨lpsClsOfNat (word &&& 31), (word >>> 5) &&& 1 == 1⟩
      let oracles : LPSOracles := {
        annotationEnd := fun _ idx =>
          if idx < n then
            let raw := (values.getD (1 + n + idx) 0).toNat
            if raw == 0 then none else some (raw - 1)
          else none
      }
      some (tokens, oracles)

/-- Output: [structuralValid, typeRangeCount, then per range start/end]. -/
-- @describe word ParserProofs.Runtime.LambdaParamSegment.run
def run (input : Input) : Result :=
  match lpsDecode input.words with
  | none => ⟨#[0, 0]⟩
  | some (tokens, oracles) =>
    let scan := lpsScanSegmentTop tokens oracles
    let out : List UInt64 := [if scan.structuralValid then 1 else 0, UInt64.ofNat scan.typeRanges.length] ++ scan.typeRanges.flatMap fun range =>
      [UInt64.ofNat range.1, UInt64.ofNat range.2]
    ⟨out.toArray⟩

end ParserProofs.Runtime.LambdaParamSegment

namespace TypeArguments.FFI

@[export kswiftk_lean_lambda_parameter_ranges]
def lambdaParameterRangesFrom (context count : USize) (preserveEmpty : UInt8) : IO UInt64 := do
  let input := callbackInput context count
  let ranges := lambdaParameterRanges input (preserveEmpty != 0)
  for (start, finish) in ranges do
    emitLambdaParameterRange context start.toUSize finish.toUSize
  return ranges.length.toUInt64

end TypeArguments.FFI
