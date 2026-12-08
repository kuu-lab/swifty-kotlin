/-
Record-shaped lambda destructuring close-index scan for the generated scan binding.
-/
import ParserProofs.LambdaDestructuringClose
import ParserProofs.Runtime.TypeArgumentScans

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

-- @describe word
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
