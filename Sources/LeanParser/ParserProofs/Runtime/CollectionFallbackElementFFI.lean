import ParserProofs.CollectionFallbackElement

namespace ParserProofs.Runtime.CollectionFallbackElementFFI

open ParserProofs.CollectionFallbackElement

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index value : UInt64) : IO Unit

private def missing : UInt64 := 0xffffffffffffffff

private def optionalType (word : UInt64) : Option UInt64 :=
  if word == missing then none else some word

/-
The header holds Any, the optional range element, and Map.Entry availability.
Node records follow in index order, starting at the receiver:
ignored [0], intersection [1, count, partIndices...], nominal
[2, isMap, argumentCount, firstArgument, secondArgument, primitiveElement],
parameter [3, count, boundIndices...].
Missing TypeIDs are UINT64_MAX. Output is one element TypeID or the two Map.Entry arguments.
-/
private def readNodes (context : USize) (count : Nat) : Option (Array Node) := do
  let word := fun index : Nat => readWord context index.toUInt64
  let mut nodes := #[]
  let mut cursor := 3
  for _ in [:count - 3] do
    if cursor == count then break
    let tag := word cursor
    match tag with
    | 0 =>
      nodes := nodes.push .ignored
      cursor := cursor + 1
    | 1 | 3 =>
      guard (cursor + 2 ≤ count)
      let childCount := (word (cursor + 1)).toNat
      cursor := cursor + 2
      guard (childCount ≤ count - cursor)
      let mut children := #[]
      for index in [cursor:cursor + childCount] do
        children := children.push (word index).toNat
      nodes := nodes.push (if tag == 1 then .intersection children.toList else .parameter children.toList)
      cursor := cursor + childCount
    | 2 =>
      guard (cursor + 6 ≤ count)
      nodes := nodes.push (.nominal {
        isMap := word (cursor + 1) == 1
        argumentCount := (word (cursor + 2)).toNat
        firstArgument := optionalType (word (cursor + 3))
        secondArgument := optionalType (word (cursor + 4))
        primitiveElement := optionalType (word (cursor + 5))
      })
      cursor := cursor + 6
    | _ => none
  return nodes

@[export kswiftk_lean_collection_fallback_element_compute]
def compute (context : USize) (count : UInt64) : IO UInt64 := do
  if count < 3 then return missing
  let some nodes := readNodes context count.toNat | return missing
  match select nodes (readWord context 0) (optionalType (readWord context 1)) (readWord context 2 == 1) with
  | .element type =>
    writeWord context 0 type
    return 1
  | .entry key value =>
    writeWord context 0 key
    writeWord context 1 value
    return 2

end ParserProofs.Runtime.CollectionFallbackElementFFI
