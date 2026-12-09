import ParserProofs.WasmMemberThunk

namespace ParserProofs.Runtime.WasmMemberThunkFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/-- The first word encodes the optional parameter count (zero for absent,
    count + 1 otherwise). Remaining words are length-prefixed UTF-8 components.
    Output is empty for no match, or the arity followed by the helper's UTF-8 bytes. -/
@[export kswiftk_lean_wasm_member_thunk_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  if total == 0 then
    throw (IO.userError "Wasm member thunk input is missing the parameter count")
  let parameterCount := match (readInput context 0).toNat with
    | 0 => none
    | count + 1 => some count
  let mut components := #[]
  let mut index := 1
  for _ in [:total - 1] do
    if index == total then break
    let count := (readInput context (UInt64.ofNat index)).toNat
    index := index + 1
    if count > total - index then
      throw (IO.userError "Wasm member thunk input ended inside a name component")
    let mut bytes := ByteArray.empty
    for offset in [:count] do
      let word := readInput context (UInt64.ofNat (index + offset))
      if word > 255 then
        throw (IO.userError "Wasm member thunk name contains a non-byte word")
      bytes := bytes.push word.toUInt8
    let some component := String.fromUTF8? bytes
      | throw (IO.userError "Wasm member thunk name is not UTF-8")
    components := components.push component
    index := index + count
  let some thunk := WasmMemberThunk.select components.toList parameterCount | return 0
  writeOutput context 0 (UInt64.ofNat thunk.arity)
  let helper := thunk.helper.toUTF8
  for i in [:helper.size] do
    writeOutput context (UInt64.ofNat (i + 1)) (UInt64.ofNat helper[i]!.toNat)
  return UInt64.ofNat (helper.size + 1)

end ParserProofs.Runtime.WasmMemberThunkFFI
