import ParserProofs.KlibDependencyOrder

namespace ParserProofs.Runtime.KlibDependencyOrderFFI

-- Input: [module name ID, dependency count, dependency name IDs...] per module.
-- Output: module indices, or module count plus the flattened index of a missing edge.
@[export kswiftk_lean_klib_dependency_order]
def run (words : Array Nat) (emptyName stdlibName : USize) (stdlibPresent : Bool) :
    Array Nat := Id.run do
  let mut modules := #[]
  let mut offset := 0
  for _ in [:words.size / 2] do
    if offset == words.size then break
    let some count := words[offset + 1]? | return #[]
    let endOffset := offset + 2 + count
    if endOffset > words.size then return #[]
    modules := modules.push ⟨words[offset]!, words.extract (offset + 2) endOffset⟩
    offset := endOffset
  if offset != words.size then return #[]
  let implicitStdlib := if stdlibPresent then some stdlibName.toNat else none
  return (KlibDependencyOrder.plan modules emptyName.toNat implicitStdlib).toArray

end ParserProofs.Runtime.KlibDependencyOrderFFI
