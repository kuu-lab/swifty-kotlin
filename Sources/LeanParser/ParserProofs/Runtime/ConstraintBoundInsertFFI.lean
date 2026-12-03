import ParserProofs.ConstraintBoundInsert

set_option warningAsError true

namespace ParserProofs.Runtime.ConstraintBoundInsertFFI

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

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

/-- Input: m, then m bound ids, then the new value id, then per bound two
    relation bits: sub(value, bound_i) then sub(bound_i, value).
    Output: count then result bound ids. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 2 then
    return (18446744073709551615 : UInt64)
  let m := (inputAt values 0).toNat
  if inputCount.toNat != 2 + m + m * 2 then
    return (18446744073709551615 : UInt64)
  -- Positions are used as proxy ids for the bound types so that oracle
  -- lookup is direct indexing instead of a scan; positions are distinct, and
  -- with a reflexive subtype oracle duplicate type ids are covered before
  -- insertion anyway, so the relabeling preserves the decision exactly.
  let positions := List.range m
  let value := m
  let relBase := 2 + m
  let sub (a b : Nat) : Bool :=
    if a == value then
      if b < m then inputAt values (relBase + b * 2) != 0 else false
    else if b == value then
      if a < m then inputAt values (relBase + a * 2 + 1) != 0 else false
    else
      false
  let result := insertNonRedundant sub positions value
  writeAll context ([UInt64.ofNat result.length] ++ result.map fun pos =>
    inputAt values (1 + pos))

@[export kswiftk_lean_constraint_bound_insert_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.ConstraintBoundInsertFFI
