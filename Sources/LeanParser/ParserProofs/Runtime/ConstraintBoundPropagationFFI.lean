import ParserProofs.ConstraintBoundPropagation

set_option warningAsError true

namespace ParserProofs.Runtime.ConstraintBoundPropagationFFI

open ParserProofs.ConstraintBoundPropagation

@[extern "kswiftk_lean_constraint_bounds_read"]
opaque readInput (context : USize) (index : USize) : UInt64

@[extern "kswiftk_lean_constraint_bounds_is_subtype"]
opaque isSubtype (context : USize) (left right : UInt32) : Bool

@[extern "kswiftk_lean_constraint_bounds_emit"]
opaque emitBound (context : USize) (field : UInt8) (row : USize) (type : UInt32)
    (origin : UInt64) : IO Unit

def decodeOrigin (word : UInt64) : Origin :=
  match word.toNat with
  | 0 => .declared
  | id + 1 => .literal id

def encodeOrigin (origin : Origin) : UInt64 :=
  match origin with
  | .declared => 0
  | .literal id => UInt64.ofNat (id + 1)

@[export kswiftk_lean_constraint_bounds_compute]
def compute (context recordCount rowCount variableCount : USize) : IO Bool := do
  let mut lower : Array LowerBounds := Array.replicate rowCount.toNat {}
  let mut upper : Array (List TypeKey) := Array.replicate rowCount.toNat []
  let mut edges : List Edge := []
  for index in [:recordCount.toNat] do
    let offset := USize.ofNat index * 4
    let field := readInput context offset
    let row := (readInput context (offset + 1)).toNat
    let value := readInput context (offset + 2)
    if row >= rowCount.toNat then
      return false
    match field with
    | 0 =>
      lower := lower.modify row fun entry => { entry with types := value.toUInt32 :: entry.types }
    | 1 =>
      upper := upper.modify row (value.toUInt32 :: ·)
    | 2 =>
      let origin := decodeOrigin (readInput context (offset + 3))
      lower := lower.modify row fun entry =>
        { entry with marks := (value.toUInt32, origin) :: entry.marks }
    | 3 =>
      if value.toNat >= rowCount.toNat then
        return false
      edges := { left := row, right := value.toNat } :: edges
    | _ => return false

  let bounds := {
    lower := lower.map fun row => { row with types := row.types.reverse }
    upper := upper.map List.reverse
  }
  let result := propagate (isSubtype context) edges.reverse bounds variableCount.toNat
  for index in [:rowCount.toNat] do
    let row := result.lower[index]?.getD {}
    let rowIndex := USize.ofNat index
    for type in row.types do
      emitBound context 0 rowIndex type 0
    for type in result.upper[index]?.getD [] do
      emitBound context 1 rowIndex type 0
    for (type, origin) in row.marks do
      emitBound context 2 rowIndex type (encodeOrigin origin)
  return true

end ParserProofs.Runtime.ConstraintBoundPropagationFFI
