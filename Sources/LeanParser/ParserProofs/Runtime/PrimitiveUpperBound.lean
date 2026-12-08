import ParserProofs.PrimitiveUpperBound

open ParserProofs.PrimitiveUpperBound

namespace ParserProofs.Runtime.PrimitiveUpperBound

structure ScanInput where
  words : Array UInt64
  arithmetic : UInt8

structure ScanResult where
  status : UInt8
  identity : UInt64
  nullability : UInt8

private def decodeNullability : UInt64 → Option Nullability
  | 0 => some .nonNull
  | 1 => some .nullable
  | 2 => some .platform
  | _ => none

/- The first word is the node count. Each node has a shape tag followed by its
   fields. Child references are node indices. Variable child lists start with
   their length. Node zero is the root. -/
private def decode (words : Array UInt64) : Option (Array Node) := do
  let count := (← words[0]?).toNat
  if count == 0 || count >= words.size then none
  let readIndex (position : Nat) := do
    let index := (← words[position]?).toNat
    if index < count then some index else none
  let readChildren (position : Nat) := do
    let length := (← words[position]?).toNat
    let stop := position + 1 + length
    if stop > words.size then none
    let mut children := #[]
    for i in [position + 1:stop] do
      children := children.push (← readIndex i)
    return (children, stop)
  let readNode (cursor : Nat) : Option (Node × Nat) := do
    match ← words[cursor]? with
    | 0 => some (.other, cursor + 1)
    | 1 => some (.nonNullAny, cursor + 1)
    | 2 => do
      let identity ← words[cursor + 1]?
      let nullability ← decodeNullability (← words[cursor + 2]?)
      return (.primitive ⟨identity, nullability⟩, cursor + 3)
    | 3 => do
      let (parts, next) ← readChildren (cursor + 1)
      return (.intersection parts, next)
    | 4 => do
      let nullability ← decodeNullability (← words[cursor + 1]?)
      let upper ← readIndex (cursor + 2)
      return (.capture nullability upper, cursor + 3)
    | 5 => do
      let nullability ← decodeNullability (← words[cursor + 1]?)
      let symbol ← words[cursor + 2]?
      let (bounds, next) ← readChildren (cursor + 3)
      return (.parameter nullability symbol bounds, next)
    | _ => none
  let mut graph := #[]
  let mut cursor := 1
  for _ in [:count] do
    let (node, next) ← readNode cursor
    graph := graph.push node
    cursor := next
  if cursor == words.size then some graph else none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  if input.arithmetic > 1 then ⟨0, 0, 0⟩
  else match decode input.words with
    | none => ⟨0, 0, 0⟩
    | some graph =>
      match resolve graph (if input.arithmetic == 1 then .arithmetic else .value) with
      | none => ⟨1, 0, 0⟩
      | some value =>
        let nullability := match value.nullability with
          | .nonNull => 0
          | .nullable => 1
          | .platform => 2
        ⟨2, value.identity, nullability⟩

end ParserProofs.Runtime.PrimitiveUpperBound
