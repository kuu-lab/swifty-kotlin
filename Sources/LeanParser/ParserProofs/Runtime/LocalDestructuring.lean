/-
Record-shaped local destructuring scan for the generated scan binding.
Input words are raw token codes (decoded inside the adapter); afterKeyword
and bareFullForm are fixed parameters. Output: opening/closing/initializerStart
fixed with (name, property, binding) entry triples in the trailing array,
or a zero status when the scan fails.
-/
import ParserProofs.LambdaAndDestructuring

namespace ParserProofs.Runtime.LocalDestructuring

open ParserProofs.LocalDestructuring

structure Input where
  words : Array UInt64
  afterKeyword : UInt64
  bareFullForm : UInt64

structure Result where
  status : UInt64
  opening : UInt64
  closing : UInt64
  initializerStart : UInt64
  entries : Array UInt64

private def decode : UInt32 → Kind
  | 1 => .missing | 2 => .name | 3 => .discard | 4 => .valKeyword | 5 => .varKeyword
  | 6 => .comma | 7 => .assign
  | 8 => .openParen | 9 => .closeParen | 10 => .openBracket | 11 => .closeBracket
  | 12 => .openBrace | 13 => .closeBrace | 14 => .openAngle | 15 => .closeAngle
  | _ => .other

private def encodeIndex : Option Nat → UInt64
  | none => 0
  | some index => UInt64.ofNat (index + 1)

-- @describe word
def run (input : Input) : Result :=
  let tokens := input.words.toList.map fun w => decode w.toUInt32
  let read := fun index =>
    if index < tokens.length then tokens.getD index .other else decode 0
  let stream : ParserProofs.LocalDestructuring.Input := ⟨tokens.length, read⟩
  match scan stream input.afterKeyword.toNat (input.bareFullForm != 0) with
  | none => ⟨0, 0, 0, 0, #[]⟩
  | some plan =>
    let entries := (plan.entries.flatMap fun entry =>
      let binding : UInt64 := match entry.binding with
        | .existing => 0 | .immutable => 1 | .mutable => 2
      [encodeIndex entry.name, encodeIndex entry.property, binding]).toArray
    ⟨1, UInt64.ofNat plan.opening, UInt64.ofNat plan.closing, UInt64.ofNat plan.initializerStart, entries⟩

end ParserProofs.Runtime.LocalDestructuring
