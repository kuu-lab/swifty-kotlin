import ParserProofs.LambdaDestructuringClose
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace ParserProofs.Runtime.LambdaDestructuringCloseFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def convertKind : TypeArguments.FFI.Kind → ParserProofs.LocalDestructuring.Kind
  | .openParen => .openParen
  | .closeParen => .closeParen
  | .openBracket => .openBracket
  | .closeBracket => .closeBracket
  | .openBrace => .openBrace
  | .closeBrace => .closeBrace
  | .openAngle => .openAngle
  | .closeAngle => .closeAngle
  | _ => .other

/-- Input: `[count, token₀, …]`. Output: close index + 1, or 0 when the first
    token is not `(`/`[` or the outer delimiter is unclosed. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 1 then
    return (18446744073709551615 : UInt64)
  let count := (inputAt values 0).toNat
  if inputCount.toNat != 1 + count then
    return (18446744073709551615 : UInt64)
  let kinds := (List.range count).map fun index =>
    convertKind (TypeArguments.FFI.decodeKind (inputAt values (1 + index)).toUInt8)
  let input : ParserProofs.LocalDestructuring.Input :=
    ⟨count, fun index => kinds.getD index .other⟩
  let result : UInt64 := match ParserProofs.LambdaDestructuringClose.closeIndex input with
    | some index => UInt64.ofNat (index + 1)
    | none => 0
  writeOutput context 0 result
  return 1

@[export kswiftk_lean_lambda_destructuring_close_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.LambdaDestructuringCloseFFI
