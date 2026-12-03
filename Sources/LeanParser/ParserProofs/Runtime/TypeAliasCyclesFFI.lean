import ParserProofs.TypeAliasCycles

set_option warningAsError true

namespace ParserProofs.Runtime.TypeAliasCyclesFFI

open TypeAliasCycles

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index value : UInt64) : IO Unit

private def decode (read : Nat → Nat) (inputCount : Nat) : Option Graph := do
  if inputCount == 0 then return ← none
  let nodeCount := read 0
  if nodeCount >= inputCount then return ← none
  let mut cursor := 1
  let mut graph := #[]
  for _ in [:nodeCount] do
    if cursor >= inputCount then return ← none
    let degree := read cursor
    cursor := cursor + 1
    if cursor + degree > inputCount then return ← none
    let mut targets := []
    for index in [cursor:cursor + degree] do
      let target := read index
      if target >= nodeCount then return ← none
      targets := target :: targets
    cursor := cursor + degree
    graph := graph.push targets
  if cursor == inputCount then some graph else none

@[export kswiftk_lean_type_alias_cycles_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  match decode (fun index => (readWord context (UInt64.ofNat index)).toNat) inputCount.toNat with
  | none => return UInt64.ofNat (2^64 - 1)
  | some graph =>
    let cyclic := detect graph
    let mut index := 0
    for node in cyclic do
      writeWord context index (UInt64.ofNat node)
      index := index + 1
    return index

end ParserProofs.Runtime.TypeAliasCyclesFFI
