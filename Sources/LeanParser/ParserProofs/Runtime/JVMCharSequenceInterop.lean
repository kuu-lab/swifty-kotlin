import Std.Data.HashSet
import ParserProofs.JVMCharSequenceInterop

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

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨false, 0, 0⟩
  | some (graph, methods, properties, occupied) =>
    let result := plan graph input.isInterface occupied.contains methods properties
    let encode := fun index : Option Nat => index.elim 0 (fun value => (value + 1).toUInt64)
    ⟨true, encode result.charAt, encode result.length⟩

end ParserProofs.Runtime.JVMCharSequenceInterop
