import ParserProofs.LambdaDestructuring

set_option warningAsError true

namespace ParserProofs.Runtime.LambdaDestructuringFFI

open ParserProofs.LambdaDestructuring

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def ldClsOfNat : Nat → LDCls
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

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let mut tokens := #[]
  for index in [:inputCount.toNat] do
    let word := (readInput context (UInt64.ofNat index)).toNat
    tokens := tokens.push (⟨ldClsOfNat (word &&& 31), (word >>> 5) &&& 1 == 1⟩ : LDToken)
  let entries := ldParseEntries tokens.toList
  for (entry, index) in entries.zipIdx do
    let base := UInt64.ofNat (index * 4)
    writeOutput context base (UInt64.ofNat entry.nameIndex)
    writeOutput context (base + 1) (if entry.hasValVar then 1 else 0)
    writeOutput context (base + 2) (if entry.mutable then 1 else 0)
    writeOutput context (base + 3) (entry.propertyIndex.map (fun i => UInt64.ofNat (i + 1)) |>.getD 0)
  return UInt64.ofNat (4 * entries.length)

@[export kswiftk_lean_lambda_destructuring_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.LambdaDestructuringFFI
