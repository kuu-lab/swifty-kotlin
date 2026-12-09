import ParserProofs.ComponentOperatorExtension

namespace ParserProofs.Runtime.ComponentOperatorExtensionFFI

open ParserProofs.ComponentOperatorExtension

@[extern "kswiftk_lean_component_extension_load_fallback"]
opaque loadFallback (context : USize) : IO USize

@[extern "kswiftk_lean_component_extension_read"]
opaque readWord (context index : USize) : IO UInt64

private def readCandidates (context count : USize) : IO (List Candidate) :=
  (List.range count.toNat).mapM fun index => do
    let word ← readWord context (USize.ofNat index)
    return {
      symbol := (word >>> 3).toUInt32
      isFunction := word &&& 1 != 0
      isOperator := word &&& 2 != 0
      receiverMatches := word &&& 4 != 0
    }

@[export kswiftk_lean_component_extension_compute]
def compute (context scopedCount : USize) : IO UInt64 := do
  let winner ← select (readCandidates context scopedCount) (do
    let count ← loadFallback context
    readCandidates context count)
  return winner.elim 0 (fun symbol => symbol.toUInt64 + 1)

end ParserProofs.Runtime.ComponentOperatorExtensionFFI
