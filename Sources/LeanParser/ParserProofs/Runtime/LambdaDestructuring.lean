/-
Record-shaped lambda destructuring entry scan for the generated scan binding.
-/
import ParserProofs.LambdaDestructuring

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
-- @describe word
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
