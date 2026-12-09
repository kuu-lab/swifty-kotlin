/-
Record-shaped inline KIR expression alias resolution for the generated scan
binding. Input layout `[nodeCount, startIndex, successor...]`; the resolved
compact index is the fixed output with valid = 0 for malformed input.
-/
import ParserProofs.InlineExprAliasResolution

namespace ParserProofs.Runtime.InlineExprAliasResolution

open ParserProofs.InlineExprAliasResolution

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  resolved : UInt64

-- @describe word
def run (input : Input) : Result :=
  let count := input.words.size
  if count < 2 then
    ⟨0, 0⟩
  else
    let nodeCount := (input.words.getD 0 0).toNat
    let start := (input.words.getD 1 0).toNat
    if nodeCount == 0 || start >= nodeCount || count != nodeCount + 2 then
      ⟨0, 0⟩
    else
      let steps := ((List.range nodeCount).map fun index =>
        (input.words.getD (index + 2) 0).toNat).toArray
      if steps.any fun target => target != nodeCount && nodeCount <= target then
        ⟨0, 0⟩
      else
        ⟨1, UInt64.ofNat (resolve steps start)⟩

end ParserProofs.Runtime.InlineExprAliasResolution
