import ParserProofs.JVMToJvm
import Std.Data.HashSet.Basic

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.JVMCharSequenceInterop

open ParserProofs.JVMCharSequenceInterop

structure ScanInput where
  words : Array UInt64
  isInterface : Bool

structure ScanResult where
  valid : Bool
  charAtPlusOne : UInt64
  lengthPlusOne : UInt64

private def decode (words : Array UInt64) : Option
    (Array SupertypeNode × List Candidate × List Candidate × Std.HashSet Nat) := do
  let nodeCount := (← words[0]?).toNat
  let methodCount := (← words[1]?).toNat
  let propertyCount := (← words[2]?).toNat
  if nodeCount == 0 || 3 + 2 * nodeCount + 6 * (methodCount + propertyCount) > words.size then
    return ← none
  let mut cursor := 3
  let mut graph := #[]
  for _ in [:nodeCount] do
    let isCharSequence := (← words[cursor]?) == 1
    let degree := (← words[cursor + 1]?).toNat
    cursor := cursor + 2
    if cursor + degree > words.size then return ← none
    let mut parents := #[]
    for index in [cursor:cursor + degree] do
      let parent := (← words[index]?).toNat
      if parent >= nodeCount then return ← none
      parents := parents.push parent
    graph := graph.push ⟨isCharSequence, parents⟩
    cursor := cursor + degree
  let mut methods := []
  let mut properties := []
  for index in [:methodCount + propertyCount] do
    let nameMatches := (← words[cursor]?) == 1
    let parameterCount := (← words[cursor + 1]?).toNat
    let firstParameterIsInt := (← words[cursor + 2]?) == 1
    let result ← match ← words[cursor + 3]? with
      | 0 => some ResultKind.other
      | 1 => some ResultKind.int
      | 2 => some ResultKind.char
      | _ => none
    let isAbstract := (← words[cursor + 4]?) == 1
    let signature := (← words[cursor + 5]?).toNat
    let candidate := ⟨nameMatches, parameterCount, firstParameterIsInt, result, isAbstract, signature⟩
    if index < methodCount then
      methods := candidate :: methods
    else
      properties := candidate :: properties
    cursor := cursor + 6
  let mut occupied : Std.HashSet Nat := {}
  for index in [cursor:words.size] do
    occupied := occupied.insert (← words[index]?).toNat
  return (graph, methods.reverse, properties.reverse, occupied)

-- @describe word ParserProofs.Runtime.JVMCharSequenceInterop.run
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨false, 0, 0⟩
  | some (graph, methods, properties, occupied) =>
    let result := plan graph input.isInterface occupied.contains methods properties
    let encode := fun index : Option Nat => index.elim 0 (fun value => (value + 1).toUInt64)
    ⟨true, encode result.charAt, encode result.length⟩

end ParserProofs.Runtime.JVMCharSequenceInterop
end

section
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

-- @describe word ParserProofs.Runtime.JVMInterfaceDefaultForwarders.run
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
end
