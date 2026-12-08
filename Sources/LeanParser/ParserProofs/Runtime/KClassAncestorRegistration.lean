/-
Typed word transport for KClass ancestor registration planning. The flat input
keeps only Sema facts; traversal state, edge eligibility, ordering, missing-node
requests, and the resulting activation script are owned by the proof module.
-/
import Std.Data.HashSet
import ParserProofs.KClassAncestorRegistration

namespace ParserProofs.Runtime.KClassAncestorRegistration

open ParserProofs.KClassAncestorRegistration

structure ScanInput where
  values : Array UInt64

structure ScanResult where
  valid : UInt8
  status : UInt8
  needed : UInt64
  words : Array UInt64

private def wordAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def decodeSymbols (values : Array UInt64) : Nat → Nat → List Nat → Option (List Nat × Nat)
  | 0, cursor, reversed => some (reversed.reverse, cursor)
  | count + 1, cursor, reversed =>
    if cursor < values.size then
      decodeSymbols values count (cursor + 1) ((wordAt values cursor).toNat :: reversed)
    else
      none

private def decodeEdges (values : Array UInt64) : Nat → Nat → List Edge → Option (List Edge × Nat)
  | 0, cursor, reversed => some (reversed.reverse, cursor)
  | count + 1, cursor, reversed =>
    if cursor + 1 < values.size then
      let edge := Edge.mk (wordAt values cursor).toNat (wordAt values (cursor + 1))
      decodeEdges values count (cursor + 2) (edge :: reversed)
    else
      none

private def decodeNodes (values : Array UInt64) : Nat → Nat → List ClassNode → Option (List ClassNode × Nat)
  | 0, cursor, reversed => some (reversed.reverse, cursor)
  | count + 1, cursor, reversed =>
    if cursor + 3 < values.size then
      let symbol := (wordAt values cursor).toNat
      let validWord := wordAt values (cursor + 1)
      let sealedWord := wordAt values (cursor + 2)
      let superCount := (wordAt values (cursor + 3)).toNat
      if validWord != 0 && validWord != 1 || sealedWord != 0 && sealedWord != 1 then
        none
      else
        match decodeEdges values superCount (cursor + 4) [] with
        | none => none
        | some (supers, afterSupers) =>
          if afterSupers >= values.size then
            none
          else
            let sealedCount := (wordAt values afterSupers).toNat
            match decodeEdges values sealedCount (afterSupers + 1) [] with
            | none => none
            | some (sealeds, afterSealeds) =>
              let node := ClassNode.mk symbol (validWord == 1) (sealedWord == 1) supers sealeds
              decodeNodes values count afterSealeds (node :: reversed)
    else
      none

private def duplicates (values : List Nat) : Bool := Id.run do
  let mut seen : Std.HashSet Nat := {}
  for value in values do
    if seen.contains value then return true
    seen := seen.insert value
  return false

private structure TransportInput where
  mode : RootMode
  root : Nat
  initialVisited : List Nat
  nodes : List ClassNode

private def decodeInput (values : Array UInt64) : Option TransportInput :=
  if values.size < 5 || wordAt values 0 != 1 then
    none
  else
    let mode :=
      if wordAt values 1 == 1 then some RootMode.transitiveOnly
      else if wordAt values 1 == 0 then some RootMode.fullVisit
      else none
    match mode with
    | none => none
    | some mode =>
      let root := (wordAt values 2).toNat
      let initialCount := (wordAt values 3).toNat
      match decodeSymbols values initialCount 4 [] with
      | none => none
      | some (initialVisited, afterInitial) =>
        if afterInitial >= values.size then
          none
        else
          let nodeCount := (wordAt values afterInitial).toNat
          match decodeNodes values nodeCount (afterInitial + 1) [] with
          | none => none
          | some (nodes, cursor) =>
            if cursor != values.size || duplicates initialVisited ||
                duplicates (nodes.map ClassNode.symbol) then
              none
            else
              some ⟨mode, root, initialVisited, nodes⟩

private def encodeEvents (events : List Event) : Array UInt64 := Id.run do
  let mut words := #[]
  for event in events do
    match event with
    | .enter symbol =>
      words := words.push 1
      words := words.push (UInt64.ofNat symbol)
    | .exit =>
      words := words.push 2
    | .token symbol =>
      words := words.push 3
      words := words.push (UInt64.ofNat symbol)
    | .preMetadata symbol =>
      words := words.push 4
      words := words.push (UInt64.ofNat symbol)
    | .postMetadata symbol =>
      words := words.push 5
      words := words.push (UInt64.ofNat symbol)
    | .sealedEdge parent child =>
      words := words.push 6
      words := words.push (UInt64.ofNat parent)
      words := words.push (UInt64.ofNat child)
  return words

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decodeInput input.values with
  | none => ⟨0, 0, 0, #[]⟩
  | some decoded =>
    match plan decoded.nodes decoded.mode decoded.root decoded.initialVisited with
    | .complete events _ =>
      ⟨1, 0, 0, encodeEvents events⟩
    | .needsSymbol symbol =>
      ⟨1, 1, UInt64.ofNat symbol, #[]⟩
    | .fuelExhausted =>
      ⟨1, 2, 0, #[]⟩

end ParserProofs.Runtime.KClassAncestorRegistration
