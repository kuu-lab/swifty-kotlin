import ParserProofs.LambdaParamSegment

set_option warningAsError true

namespace ParserProofs.Runtime.LambdaParamSegmentFFI

open ParserProofs.LambdaParamSegment

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def lpsClsOfNat : Nat → LPSCls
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

/-- Input layout: [0] = n, [1+i] = token i (class in low 5 bits, hasText bit 5),
    [1+n+i] = annotation end for position i (0 = none, else next + 1). -/
def lpsDecode (values : Array UInt64) : Option (List LPSToken × LPSOracles) :=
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

def readValues (context : USize) (count : Nat) : IO (Array UInt64) := do
  let mut values := #[]
  for index in List.range count do
    values := values.push (readInput context (UInt64.ofNat index))
  return values

/-- Output: [structuralValid, rangeCount, then per range 2 words (start, end)]. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  match lpsDecode values with
  | none => return (18446744073709551615 : UInt64)
  | some (tokens, oracles) =>
    let scan := lpsScanSegmentTop tokens oracles
    let mut out : List UInt64 := [if scan.structuralValid then 1 else 0, UInt64.ofNat scan.typeRanges.length]
    for range in scan.typeRanges do
      out := out ++ [UInt64.ofNat range.1, UInt64.ofNat range.2]
    for pair in out.zipIdx do
      writeOutput context (UInt64.ofNat pair.2) pair.1
    return UInt64.ofNat out.length

@[export kswiftk_lean_lambda_param_segment_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.LambdaParamSegmentFFI
