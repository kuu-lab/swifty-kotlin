/-
FFI for the serializer property selection.

Input words: `[childCount, per child: eligible, nameId, argCount,
  per arg: byteCount, bytes...]`.
Output words: `[selectedCount, per selected: nameId, shapedFlag,
  byteCount, bytes...]` — shapedFlag 0 means the property name is used.
-/
import ParserProofs.SerializerProperties

namespace ParserProofs.Runtime.SerializerPropertiesFFI

open ParserProofs

@[extern "kswiftk_lean_serializer_properties_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_serializer_properties_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

partial def readArgs (read : Nat → UInt64) (start : Nat) (count : Nat) : List (List Nat) × Nat :=
  match count with
  | 0 => ([], start)
  | n + 1 =>
    let byteCount := (read start).toNat
    let bytes := (List.range byteCount).map (fun i => (read (start + 1 + i)).toNat)
    let (rest, next) := readArgs read (start + 1 + byteCount) n
    (bytes :: rest, next)

@[export kswiftk_lean_serializer_properties_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount == 0 then
    return failure
  let read := fun i => readWord context (UInt64.ofNat i)
  let childCount := (read 0).toNat
  let mut children : List SPChild := []
  let mut pos := 1
  for _ in [0:childCount] do
    let eligible := read pos != 0
    let nameId := (read (pos + 1)).toNat
    let argCount := (read (pos + 2)).toNat
    let (args, next) := readArgs read (pos + 3) argCount
    children := ⟨eligible, nameId, args⟩ :: children
    pos := next
  let selected := spScan children.reverse
  writeWord context (UInt64.ofNat selected.length)
  let mut written := 1
  for sel in selected do
    writeWord context (UInt64.ofNat sel.nameId)
    match sel.serialBytes with
    | none =>
      writeWord context 0
      writeWord context 0
      written := written + 3
    | some bytes =>
      writeWord context 1
      writeWord context (UInt64.ofNat bytes.length)
      written := written + 3
      for b in bytes do
        writeWord context (UInt64.ofNat b)
        written := written + 1
  return UInt64.ofNat written

end ParserProofs.Runtime.SerializerPropertiesFFI
