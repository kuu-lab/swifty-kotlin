import ParserProofs.AndroidXMLAttributeOrder

namespace ParserProofs.Runtime.AndroidXMLAttributeOrderFFI

open ParserProofs.AndroidXMLAttributeOrder

@[extern "kswiftk_lean_word_plan_read_input"]
private opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
private opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/-- Input contains length-prefixed name prefixes in Swift's stable name order.
    Each character is its ASCII value or zero. Output indexes that input name order. -/
@[export kswiftk_lean_android_xml_attribute_order_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  let mut cursor := 0
  let mut names := []
  while cursor < count do
    let length := (readInput context cursor.toUInt64).toNat
    cursor := cursor + 1
    if length > count - cursor then return failure
    let mut name := []
    for _ in [:length] do
      let word := readInput context cursor.toUInt64
      if word > 127 then return failure
      name := word.toUInt8 :: name
      cursor := cursor + 1
    names := name.reverse :: names
  let indices := orderedIndices names.reverse
  for (index, position) in indices.zipIdx do
    writeOutput context position.toUInt64 index.toUInt64
  return indices.length.toUInt64

end ParserProofs.Runtime.AndroidXMLAttributeOrderFFI
