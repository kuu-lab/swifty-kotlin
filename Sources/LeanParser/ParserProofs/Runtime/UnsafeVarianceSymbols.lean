import ParserProofs.UnsafeVarianceSymbols

namespace ParserProofs.Runtime.UnsafeVarianceSymbols

open ParserProofs.UnsafeVarianceSymbols

@[extern "kswiftk_lean_unsafe_variance_exchange"]
opaque exchange (context : USize) (request : UInt8) (word : UInt64) : IO UInt64

private def absent : UInt64 := 0xffffffffffffffff

private def readChildren (context : USize) (count : UInt64) : IO (List UInt32) := do
  let mut children := []
  for index in [0:count.toNat] do
    let word ← exchange context 2 index.toUInt64
    if word != absent then
      children := word.toNat.toUInt32 :: children
  return children.reverse

private def loadReference (context : USize) (ref : UInt32) : IO Reference := do
  let word ← exchange context 0 ref.toNat.toUInt64
  if word >>> 63 != 0 then
    return .annotation word.toNat.toUInt32 ((word >>> 62) &&& 1 != 0)
  return .branches (← readChildren context word)

private def loadResolvedType (context : USize) (type : UInt32) : IO ResolvedType := do
  let word ← exchange context 1 type.toNat.toUInt64
  if word >>> 63 != 0 then
    return .parameter word.toNat.toUInt32 ((word >>> 62) &&& 1 != 0)
  return .branches (← readChildren context word)

private def inspect (context : USize) (base : UInt32) (symbols : Std.HashSet UInt32) :
    IO (Std.HashSet UInt32) := do
  let type ← exchange context 3 base.toNat.toUInt64
  if type == absent then
    return symbols
  collectResolved (loadResolvedType context) (fun symbol => do
    return (← exchange context 4 symbol.toNat.toUInt64) != 0) [type.toNat.toUInt32] symbols

@[export kswiftk_lean_unsafe_variance_collect]
def collect (context : USize) (root : UInt32) : IO UInt64 := do
  let symbols ← collectReferences (loadReference context) (inspect context) [root] ∅
  for symbol in symbols do
    let _ ← exchange context 5 symbol.toNat.toUInt64
  return 0

end ParserProofs.Runtime.UnsafeVarianceSymbols
