import ParserProofs.JVMContextResolution

namespace ParserProofs.Runtime.JVMContextResolutionFFI

open ParserProofs.JVMContextResolution

@[extern "kswiftk_lean_jvm_context_probe"]
opaque probe (context : USize) (kind : UInt8) (index : USize) : IO UInt8

@[export kswiftk_lean_jvm_context_resolution_compute]
def compute (context : USize) (hasBoundSymbol : UInt8) (scopeCount implicitCount : USize) : IO UInt64 := do
  let compatible (query : Query) : IO Bool := do
    let result ← match query with
      | .boundReceiver => probe context 0 0
      | .local scope => probe context 1 (USize.ofNat scope)
      | .implicit index => probe context 2 (USize.ofNat index)
    return result != 0
  return if ← resolve compatible (hasBoundSymbol != 0) scopeCount.toNat implicitCount.toNat then 1 else 0

end ParserProofs.Runtime.JVMContextResolutionFFI
