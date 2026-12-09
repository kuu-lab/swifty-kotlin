import ParserProofs.JVMAnnotationProxyOrder

namespace ParserProofs.Runtime.JVMAnnotationProxyOrder

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

-- Input starts with the member count. Each member is either 0 for required, or
-- a UTF-16 length plus one followed by its code units. Output is a permutation
-- of the zero-based input indices.
@[export kswiftk_lean_jvm_annotation_proxy_order_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount == 0 then return failure
  let limit := inputCount.toNat
  let count := (readInput context 0).toNat
  if count >= limit then return failure
  let mut cursor := 1
  let mut names := []
  for _ in [0:count] do
    if cursor >= limit then return failure
    let marker := (readInput context (UInt64.ofNat cursor)).toNat
    cursor := cursor + 1
    if marker == 0 then
      names := none :: names
    else
      let endIndex := cursor + (marker - 1)
      if endIndex > limit then return failure
      let mut units := []
      for index in [cursor:endIndex] do
        let word := readInput context (UInt64.ofNat index)
        if word > 65535 then return failure
        units := word.toUInt16 :: units
      names := some units.reverse :: names
      cursor := endIndex
  if cursor != limit then return failure
  let order := ParserProofs.JVMAnnotationProxyOrder.memberOrder names.reverse
  for (index, position) in order.zipIdx do
    writeOutput context (UInt64.ofNat position) (UInt64.ofNat index)
  return UInt64.ofNat order.length

end ParserProofs.Runtime.JVMAnnotationProxyOrder
