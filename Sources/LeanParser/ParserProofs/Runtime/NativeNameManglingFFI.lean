import ParserProofs.NativeNameMangling

set_option warningAsError true

namespace ParserProofs.Runtime.NativeNameManglingFFI

open ParserProofs.NativeNameMangling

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
    throw (IO.userError s!"Native name mangling expects {label}")
  return (readInput context (UInt64.ofNat index)).toNat

private def readBytes (context : USize) (inputCount start length : Nat) : IO (NMBytes × Nat) := do
  if start > inputCount || length > inputCount - start then
    throw (IO.userError "Native name mangling input ended inside a string")
  let mut reversed : NMBytes := []
  for offset in [:length] do
    let word := readInput context (UInt64.ofNat (start + offset))
    if word > 255 then
      throw (IO.userError "Native name mangling input is not a byte sequence")
    reversed := word.toUInt8 :: reversed
  return (reversed.reverse, start + length)

private def readString (context : USize) (inputCount index : Nat) (label : String) : IO (NMBytes × Nat) := do
  let length ← readNat context inputCount index label
  readBytes context inputCount (index + 1) length

private def readComponent (context : USize) (inputCount index : Nat) : IO (NMComponent × Nat) := do
  let characterCount ← readNat context inputCount index "a component character count"
  let byteCount ← readNat context inputCount (index + 1) "a component byte count"
  let (bytes, next) ← readBytes context inputCount (index + 2) byteCount
  return (⟨bytes, characterCount⟩, next)

/-- Input is length-prefixed UTF-8 module/signature strings, counted
    `(character count, byte count, bytes)` fully-qualified components, and
    numeric symbol/declaration kind tags. Output is one byte count followed by
    the mangled UTF-8 link name. -/
@[export kswiftk_lean_native_name_mangling_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  let (moduleName, componentCountIndex) ← readString context total 0 "a module byte count"
  let componentCount ← readNat context total componentCountIndex "a component count"
  let mut index := componentCountIndex + 1
  let mut reversedComponents : List NMComponent := []
  for _ in [:componentCount] do
    let (component, next) ← readComponent context total index
    reversedComponents := component :: reversedComponents
    index := next
  let symbolKind ← readNat context total index "a symbol kind"
  let declKind ← readNat context total (index + 1) "a declaration kind"
  let (signature, finalIndex) ← readString context total (index + 2) "a signature byte count"
  if finalIndex != total then
    throw (IO.userError "Native name mangling input has trailing words")
  let mangled := nmMangle {
    moduleName := moduleName
    fqComponents := reversedComponents.reverse
    symbolKind := symbolKind
    declKind := declKind
    signature := signature
  }
  writeAll context ([UInt64.ofNat mangled.length] ++ mangled.map fun byte => UInt64.ofNat byte.toNat)

end ParserProofs.Runtime.NativeNameManglingFFI
