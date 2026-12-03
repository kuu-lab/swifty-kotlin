/-
Record-shaped type alias cycle detection for the generated word binding.
Input: nodeCount, then per node degree and that many targets. Output: valid
flag then the cyclic node ids.
-/
import ParserProofs.TypeAliasCycles

open ParserProofs.TypeAliasCycles

namespace ParserProofs.Runtime.TypeAliasCycles

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  cyclic : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : Nat :=
  (words.getD index 0).toNat

private def decode (words : Array UInt64) : Option (Array (List Nat)) := do
  let inputCount := words.size
  if inputCount == 0 then none
  let nodeCount := wordAt words 0
  if nodeCount >= inputCount then none
  let mut cursor := 1
  let mut graph := #[]
  for _ in [:nodeCount] do
    if cursor >= inputCount then none
    let degree := wordAt words cursor
    cursor := cursor + 1
    if cursor + degree > inputCount then none
    let mut targets := []
    for index in [cursor:cursor + degree] do
      let target := wordAt words index
      if target >= nodeCount then none
      targets := target :: targets
    cursor := cursor + degree
    graph := graph.push targets
  if cursor == inputCount then some graph else none

def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, #[]⟩
  | some graph =>
    let cyclic := detect graph
    ⟨1, (cyclic.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.TypeAliasCycles
