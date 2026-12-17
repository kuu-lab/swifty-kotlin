namespace ParserProofs.JVMJavaAncestry

-- Each name is its own inclusive ancestor. The caller queries direct parents,
-- not the imported class, whose visible parent list may have been rewritten.
def propagate (children : Array (List Nat)) (initial : Array UInt64)
    (root : Nat) (bit : UInt64) : Array UInt64 := Id.run do
  let mut masks := initial
  let mut pending := [root]
  -- Mark on enqueue: each vertex is enqueued at most once for this bit.
  masks := masks.set! root (masks[root]! ||| bit)
  for _ in [:children.size] do
    let parent :: rest := pending | break
    pending := rest
    for child in children[parent]! do
      let value := masks[child]!
      if value &&& bit == 0 then
        masks := masks.set! child (value ||| bit)
        pending := child :: pending
  return masks

def classify (children : Array (List Nat)) : Array UInt64 := Id.run do
  let mut masks := Array.replicate children.size (0 : UInt64)
  for root in [:min 4 children.size] do
    masks := propagate children masks root (1 <<< root.toUInt64)
  return masks

#guard classify #[[4], [5], [], [], [5, 5], [4], []] == #[1, 2, 4, 8, 3, 3, 0]
#guard classify #[[1], [2], [3], [0]] == #[15, 15, 15, 15]

end ParserProofs.JVMJavaAncestry
