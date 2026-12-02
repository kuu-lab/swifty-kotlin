import ParserProofs.InlineLabelRelocation

namespace ParserProofs.Runtime.InlineLabelRelocationFFI

@[extern "kswiftk_lean_inline_labels_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_inline_labels_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

@[export kswiftk_lean_inline_labels_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let first := (readInput context 0).toNat
  let limit := (readInput context 1).toNat
  let mut sources := []
  for index in [2:inputCount.toNat] do
    sources := (readInput context (UInt64.ofNat index)).toNat :: sources
  let some result := InlineLabelRelocation.plan sources first limit
    | return 0
  writeOutput context 0 (UInt64.ofNat result.nextLabel)
  let mut offset : UInt64 := 1
  for (source, target) in result.entries do
    writeOutput context offset (UInt64.ofNat source)
    writeOutput context (offset + 1) (UInt64.ofNat target)
    offset := offset + 2
  return offset

end ParserProofs.Runtime.InlineLabelRelocationFFI
