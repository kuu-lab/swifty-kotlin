/-
Record-shaped lambda parameter segment scan for the generated scan binding.
-/
import ParserProofs.LambdaParamSegment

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
-- @describe word
def run (input : Input) : Result :=
  match lpsDecode input.words with
  | none => ⟨#[0, 0]⟩
  | some (tokens, oracles) =>
    let scan := lpsScanSegmentTop tokens oracles
    let out : List UInt64 := [if scan.structuralValid then 1 else 0, UInt64.ofNat scan.typeRanges.length] ++ scan.typeRanges.flatMap fun range =>
      [UInt64.ofNat range.1, UInt64.ofNat range.2]
    ⟨out.toArray⟩

end ParserProofs.Runtime.LambdaParamSegment
