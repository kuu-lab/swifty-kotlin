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

/-- Input layout:
    [0]            token count n
    [1 + i]        token i: class in low 5 bits, hasText in bit 5
    [1 + n + i]    annotation end for position i: 0 = none, else next + 1
    [1 + 2n + s*(n+1) + e]  typeWellFormed bit for range (s, e), e ≤ n -/
def ldDecode (values : Array UInt64) : Option (List LDToken × LDOracles) :=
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

def readValues (context : USize) (count : Nat) : IO (Array UInt64) := do
  let mut values := #[]
  for index in List.range count do
    values := values.push (readInput context (UInt64.ofNat index))
  return values

/-- Output: [valid, entryCount, then per entry 4 words:
    nameIdx, hasValVar, mutable, propertyIdx + 1 (0 = none)]. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  match ldDecode values with
  | none => return (18446744073709551615 : UInt64)
  | some (tokens, oracles) =>
    let n := tokens.length
    let valid := ldIsEntries tokens oracles (2 * (n + 2))
    let entries := ldParseEntries tokens
    let mut out : List UInt64 := [if valid then 1 else 0, UInt64.ofNat entries.length]
    for entry in entries do
      out := out ++ [
        UInt64.ofNat entry.nameIndex,
        if entry.hasValVar then 1 else 0,
        if entry.mutable then 1 else 0,
        match entry.propertyIndex with
        | some p => UInt64.ofNat (p + 1)
        | none => 0
      ]
    for pair in out.zipIdx do
      writeOutput context (UInt64.ofNat pair.2) pair.1
    return UInt64.ofNat out.length

@[export kswiftk_lean_lambda_destructuring_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.LambdaDestructuringFFI
