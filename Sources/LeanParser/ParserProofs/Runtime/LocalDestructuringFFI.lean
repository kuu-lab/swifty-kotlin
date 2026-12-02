import ParserProofs.LocalDestructuring
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace ParserProofs.LocalDestructuring.FFI

@[extern "kswiftk_lean_write_local_destructuring"]
opaque writeRow (context first second third : USize) : IO Unit

def decode : UInt32 → Kind
  | 1 => .missing | 2 => .name | 3 => .discard | 4 => .valKeyword | 5 => .varKeyword
  | 6 => .comma | 7 => .assign
  | 8 => .openParen | 9 => .closeParen | 10 => .openBracket | 11 => .closeBracket
  | 12 => .openBrace | 13 => .closeBrace | 14 => .openAngle | 15 => .closeAngle
  | _ => .other

def encodeIndex : Option Nat → USize
  | none => 0
  | some index => (index + 1).toUSize

@[export kswiftk_lean_local_destructuring]
def run (context count afterKeyword : USize) (bareFullForm : UInt8) : IO UInt64 := do
  let read := fun index : Nat => decode (TypeArguments.FFI.readToken context index.toUSize)
  let some plan := scan ⟨count.toNat, read⟩ afterKeyword.toNat (bareFullForm != 0) | return 0
  writeRow context plan.opening.toUSize plan.closing.toUSize plan.initializerStart.toUSize
  for entry in plan.entries do
    let binding : USize := match entry.binding with
      | .existing => 0 | .immutable => 1 | .mutable => 2
    writeRow context (encodeIndex entry.name) (encodeIndex entry.property) binding
  return 1

end ParserProofs.LocalDestructuring.FFI
