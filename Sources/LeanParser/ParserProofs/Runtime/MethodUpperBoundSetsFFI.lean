import ParserProofs.MethodUpperBoundSets

set_option warningAsError true

namespace ParserProofs.Runtime.MethodUpperBoundSetsFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

open ParserProofs

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

/-- Input layout: nPairs, then nPairs equivalence pairs (2 cells each), then
    nBinders, then per binder: countL, countL ids, countR, countR ids.
    Output: single cell, 1 when the bound sets match, 0 otherwise. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 2 then
    return (18446744073709551615 : UInt64)
  let nPairs := (inputAt values 0).toNat
  let pairsStart := 1
  let binderCountIdx := pairsStart + nPairs * 2
  if inputCount.toNat < binderCountIdx + 1 then
    return (18446744073709551615 : UInt64)
  let eqPair (a b : Nat) : Bool :=
    (List.range nPairs).any fun i =>
      (inputAt values (pairsStart + i * 2)).toNat == a &&
        (inputAt values (pairsStart + i * 2 + 1)).toNat == b
  let nBinders := (inputAt values binderCountIdx).toNat
  let mut cursor := binderCountIdx + 1
  let mut result := true
  let mut valid := true
  for _ in [:nBinders] do
    let countL := (inputAt values cursor).toNat
    let ls := (List.range countL).map fun i => (inputAt values (cursor + 1 + i)).toNat
    let cursor2 := cursor + 1 + countL
    let countR := (inputAt values cursor2).toNat
    let rs := (List.range countR).map fun i => (inputAt values (cursor2 + 1 + i)).toNat
    cursor := cursor2 + 1 + countR
    if cursor > inputCount.toNat then
      valid := false
    if !(boundsMatch eqPair ls rs) then
      result := false
  if !valid || cursor != inputCount.toNat then
    return (18446744073709551615 : UInt64)
  writeOutput context 0 (if result then 1 else 0)
  return 1

@[export kswiftk_lean_method_upper_bound_sets_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.MethodUpperBoundSetsFFI
