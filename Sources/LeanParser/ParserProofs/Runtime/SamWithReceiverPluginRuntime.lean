import ParserProofs.CompilerPluginSelectionPlans

namespace ParserProofs.Runtime.PluginSelection

def readWord (bytes : ByteArray) (position : Nat) : Option (Nat × Nat) :=
  if position + 8 <= bytes.size then
    let word := (List.range 8).foldl (fun acc offset =>
      acc + bytes[position + offset]!.toNat * 256 ^ offset) 0
    some (word, position + 8)
  else none

def readString (bytes : ByteArray) (position : Nat) : Option (String × Nat) := do
  let (length, start) ← readWord bytes position
  let finish := start + length
  if finish > bytes.size then none
  else
    let text ← String.fromUTF8? (bytes.extract start finish)
    some (text, finish)

private def readRows (readRow : Nat → Option (α × Nat)) :
    Nat → Nat → List α → Option (List α × Nat)
  | 0, position, rows => some (rows.reverse, position)
  | count + 1, position, rows => do
    let (row, next) ← readRow position
    readRows readRow count next (row :: rows)

def readCounted (bytes : ByteArray) (readRow : Nat → Option (α × Nat))
    (position : Nat) : Option (List α × Nat) := do
  let (count, start) ← readWord bytes position
  readRows readRow count start []

def readAnnotations (bytes : ByteArray) (position : Nat) : Option (List String × Nat) :=
  readCounted bytes (readString bytes) position

def parseInput (bytes : ByteArray) (readEntity : Nat → Option (α × Nat)) :
    Option (List String × List α) := do
  let (triggers, position) ← readAnnotations bytes 0
  let (entities, finish) ← readCounted bytes readEntity position
  if finish == bytes.size then some (triggers, entities) else none

def packSelection (selected : List Nat) : Array UInt64 :=
  selected.foldl (fun acc index => acc.push (UInt64.ofNat index)) #[UInt64.ofNat selected.length]

end ParserProofs.Runtime.PluginSelection

namespace ParserProofs.Runtime.SamWithReceiverSelection

open ParserProofs.SamWithReceiverSelection
open ParserProofs.Runtime.PluginSelection

structure ScanInput where
  bytes : ByteArray
  matchAnnotations : Bool

structure ScanResult where
  words : Array UInt64

private def readCandidate (bytes : ByteArray) (position : Nat) : Option (Candidate × Nat) := do
  let (flags, position) ← readWord bytes position
  let (annotations, position) ← readAnnotations bytes position
  some (⟨flags.testBit 0, flags.testBit 1, flags.testBit 2, flags.testBit 3, annotations⟩, position)

-- @describe word ParserProofs.Runtime.SamWithReceiverSelection.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes (readCandidate input.bytes) with
  | none => ⟨#[]⟩
  | some (triggers, candidates) =>
    let selected := if input.matchAnnotations then select triggers candidates else selectShapes candidates
    ⟨packSelection selected⟩

end ParserProofs.Runtime.SamWithReceiverSelection
