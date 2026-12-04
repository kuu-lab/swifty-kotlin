import ParserProofs.InlineExprAliasResolution

/-!
FFI wrapper for inline KIR expression alias resolution.

Input layout is `[nodeCount, startIndex, successor...]`. Node IDs are compacted
by the Swift caller. A successor equal to `nodeCount` is the terminal sentinel;
any other successor must be a valid node index. The result is the resolved
compact node index, or `UInt64.max` for malformed input.
-/
namespace ParserProofs.Runtime.InlineExprAliasResolutionFFI

open ParserProofs.InlineExprAliasResolution

@[extern "kswiftk_lean_inline_expr_alias_resolution_read"]
private opaque readWord (context : USize) (index : UInt64) : UInt64

private def readSteps (context : USize) (nodeCount : Nat) : Option StepTable := do
  let mut steps := Array.mkEmpty nodeCount
  for index in [:nodeCount] do
    let target := (readWord context (UInt64.ofNat (index + 2))).toNat
    if target != nodeCount && nodeCount <= target then
      none
    steps := steps.push target
  return steps

@[export kswiftk_lean_inline_expr_alias_resolution_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 2 then return failure
  let nodeCount := (readWord context 0).toNat
  let start := (readWord context 1).toNat
  if nodeCount == 0 || start >= nodeCount || count != nodeCount + 2 then
    return failure
  let some steps := readSteps context nodeCount | return failure
  return UInt64.ofNat (resolve steps start)

end ParserProofs.Runtime.InlineExprAliasResolutionFFI
