import ParserProofs.JVMInterfaceDefaultForwarders
import Std.Data.HashSet

namespace ParserProofs.Runtime.JVMInterfaceDefaultForwarders

open ParserProofs.JVMInterfaceDefaultForwarders

structure ScanInput where
  rows : Array UInt64
  groupCount : UInt64
  declarationEdgeCount : UInt64

structure ScanResult where
  valid : Bool
  selections : Array UInt64

private def dispatchCode : Dispatch → UInt64
  | .source => 1
  | .foreignSpecial => 2
  | .foreignLegacy => 3

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let edgeCount := input.declarationEdgeCount.toNat
  if 2 * edgeCount > input.rows.size then return ⟨false, #[]⟩
  let mut subtypes : Std.HashSet (UInt64 × UInt64) := {}
  for edge in [:edgeCount] do
    subtypes := subtypes.insert (input.rows[2 * edge]!, input.rows[2 * edge + 1]!)
  let mut selections := #[]
  let mut start := 2 * edgeCount
  for _ in [:input.groupCount.toNat] do
    if start + 3 > input.rows.size then return ⟨false, #[]⟩
    let inherited := input.rows[start]! != 0
    let existingCount := input.rows[start + 1]!.toNat
    let candidateCount := input.rows[start + 2]!.toNat
    let candidateStart := start + 3 + existingCount
    let finish := candidateStart + 6 * candidateCount
    if finish > input.rows.size then return ⟨false, #[]⟩
    let existing := (input.rows.extract (start + 3) candidateStart).toList.map (· != 0)
    let candidates := (List.range candidateCount).map fun i =>
      let offset := candidateStart + i * 6
      Candidate.mk input.rows[offset]! input.rows[offset + 1]! (input.rows[offset + 2]! != 0)
        (input.rows[offset + 3]! != 0) (input.rows[offset + 4]! != 0) (input.rows[offset + 5]! != 0)
    match select inherited existing candidates (fun child parent => subtypes.contains (child, parent)) with
    | some (index, dispatch) => selections := (selections.push index.toUInt64).push (dispatchCode dispatch)
    | none => selections := (selections.push 0).push 0
    start := finish
  return if start == input.rows.size then ⟨true, selections⟩ else ⟨false, #[]⟩

end ParserProofs.Runtime.JVMInterfaceDefaultForwarders
