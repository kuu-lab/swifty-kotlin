import Std.Data.HashSet
import ParserProofs.AllOpenSelection

set_option warningAsError true

namespace ParserProofs.Runtime.AllOpenSelection

open ParserProofs.AllOpenSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

private def readU64LE (bytes : ByteArray) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.size then
    let v : Nat :=
      (bytes.get! pos).toNat +
      (bytes.get! (pos + 1)).toNat * 256 +
      (bytes.get! (pos + 2)).toNat * 65536 +
      (bytes.get! (pos + 3)).toNat * 16777216 +
      (bytes.get! (pos + 4)).toNat * 4294967296 +
      (bytes.get! (pos + 5)).toNat * 1099511627776 +
      (bytes.get! (pos + 6)).toNat * 281474976710656 +
      (bytes.get! (pos + 7)).toNat * 72057594037927936
    some (v, pos + 8)
  else
    none

private def readString (bytes : ByteArray) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64LE bytes pos
  if afterLength + count <= bytes.size then
    let text ← String.fromUTF8? (bytes.extract afterLength (afterLength + count))
    return (text, afterLength + count)
  else
    none

private structure ParsedEntity where
  kind : Nat
  parentPlusOne : Nat
  isPrivate : Bool
  flags : Nat
  hasTriggerAnnotation : Bool
  deriving Inhabited

private def selectFast (bytes : ByteArray) : Option (Array UInt64) := Id.run do
  let some (triggerCount, pos0) := readU64LE bytes 0 | return none
  let mut pos := pos0
  let mut triggerSet : Std.HashSet String := {}
  for _ in [0:triggerCount] do
    let some (text, nextPos) := readString bytes pos | return none
    triggerSet := triggerSet.insert text
    pos := nextPos

  let some (entityCount, pos1) := readU64LE bytes pos | return none
  pos := pos1
  let mut entities : Array ParsedEntity := Array.mkEmpty entityCount
  for _ in [0:entityCount] do
    let some (kind, p1) := readU64LE bytes pos | return none
    let some (parent, p2) := readU64LE bytes p1 | return none
    let some (privateFlag, p3) := readU64LE bytes p2 | return none
    let some (flags, p4) := readU64LE bytes p3 | return none
    let some (annotationCount, p5) := readU64LE bytes p4 | return none
    pos := p5
    let mut matched := false
    for _ in [0:annotationCount] do
      let some (ann, nextPos) := readString bytes pos | return none
      if !matched && triggerSet.contains ann then
        matched := true
      pos := nextPos
    entities := entities.push {
      kind := kind
      parentPlusOne := parent
      isPrivate := privateFlag != 0
      flags := flags
      hasTriggerAnnotation := matched
    }

  if pos != bytes.size then
    return none

  let mut classes : Array Nat := #[]
  let mut classSet : Std.HashSet Nat := {}
  for idx in [0:entities.size] do
    let e := entities[idx]!
    if e.kind == kindClass &&
       !hasFlag e.flags flagSynthetic &&
       !hasFlag e.flags flagImported &&
       !hasFlag e.flags flagPrecomputed &&
       e.hasTriggerAnnotation then
      classes := classes.push idx
      classSet := classSet.insert idx

  let mut members : Array Nat := #[]
  for idx in [0:entities.size] do
    let e := entities[idx]!
    if e.parentPlusOne != 0 &&
       classSet.contains (e.parentPlusOne - 1) &&
       openableMemberKind e.kind &&
       !e.isPrivate &&
       !hasFlag e.flags flagFinal &&
       !hasFlag e.flags flagSynthetic &&
       !hasFlag e.flags flagImported then
      members := members.push idx

  let mut words : Array UInt64 := Array.mkEmpty (1 + classes.size + members.size)
  words := words.push (UInt64.ofNat (classes.size + members.size))
  for idx in classes do
    words := words.push (UInt64.ofNat idx)
  for idx in members do
    words := words.push (UInt64.ofNat idx)
  return some words

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match selectFast input.bytes with
  | none => ⟨#[0]⟩
  | some words => ⟨words⟩

end ParserProofs.Runtime.AllOpenSelection
