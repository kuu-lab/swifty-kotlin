import ParserProofs.WasmBoxUnbox

set_option warningAsError true

namespace ParserProofs.Runtime.WasmBoxUnboxFFI

open ParserProofs.WasmBoxUnbox

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def readNat (context : USize) (inputCount index : Nat) (label : String) : IO Nat := do
  if index >= inputCount then
    throw (IO.userError s!"Wasm box/unbox classification expects {label}")
  return (readInput context (UInt64.ofNat index)).toNat

private def familyTag : WBUNameFamily → UInt64
  | .none => 0
  | .box => 1
  | .unbox => 2

/-- Input is one byte count followed by the UTF-8 callee-name bytes. Output is
    the family tag (none=0, box=1, unbox=2), then a helper byte count and the
    selected helper's UTF-8 bytes. A family member with no exact helper mapping
    has a zero helper byte count. -/
@[export kswiftk_lean_wasm_box_unbox_classify]
def classify (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  let byteCount ← readNat context total 0 "a name byte count"
  if byteCount + 1 != total then
    throw (IO.userError "Wasm box/unbox classification input has trailing or missing words")
  let mut reversed : WBUBytes := []
  for offset in [:byteCount] do
    let word := readInput context (UInt64.ofNat (offset + 1))
    if word > 255 then
      throw (IO.userError "Wasm box/unbox classification input is not a byte sequence")
    reversed := word.toUInt8 :: reversed
  let name := reversed.reverse
  let family := wbuFamily name
  let helper := (wbuHelperFor family name).getD []
  writeAll context (
    [familyTag family, UInt64.ofNat helper.length] ++
      helper.map fun byte => UInt64.ofNat byte.toNat)

end ParserProofs.Runtime.WasmBoxUnboxFFI
