import ParserProofs.KlibLambdaCaptures

/-!
FFI wrapper for imported lambda capture collection.

Input layout is
`[hasRoot, rootBody, nodeCount, edgeCount, referenceCount, availableCount,
  edgeSource, edgeTarget, ..., referenceBody, referenceSignature, ...,
  availableSignature...]`.
Body indexes are serialized indexes; the model internally shifts them by one
because graph node zero is artificial. `nodeCount` is the total graph node
count including that artificial root. Edges must not repeat, reference rows are
`(body, signature)`, and available signatures must be strictly ascending. The
output is the capture list itself, with no status prefix.
-/

namespace ParserProofs.Runtime.KlibLambdaCapturesFFI

open ParserProofs.KlibLambdaCaptures

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readEdges (context : USize) (inputCount cursor count nodeCount : Nat) :
    Option (List CaptureEdge × Nat) := do
  guard (cursor ≤ inputCount)
  guard (count * 2 ≤ inputCount - cursor)
  let mut edges : List CaptureEdge := []
  let mut next := cursor
  for _ in [:count] do
    let source := (readInput context next.toUInt64).toNat
    let target := (readInput context (next + 1).toUInt64).toNat
    guard (source + 1 < nodeCount)
    guard (target + 1 < nodeCount)
    let edge : CaptureEdge := { source := source, target := target }
    guard (!edges.any fun existing => existing == edge)
    edges := edge :: edges
    next := next + 2
  return (edges.reverse, next)

private def readReferences (context : USize) (inputCount cursor count nodeCount : Nat) :
    Option (List CaptureReference × Nat) := do
  guard (cursor ≤ inputCount)
  guard (count * 2 ≤ inputCount - cursor)
  let mut refs : List CaptureReference := []
  let mut next := cursor
  for _ in [:count] do
    let body := (readInput context next.toUInt64).toNat
    let signature := (readInput context (next + 1).toUInt64).toNat
    guard (body + 1 < nodeCount)
    refs := ({ body := body, signature := signature } : CaptureReference) :: refs
    next := next + 2
  return (refs.reverse, next)

private def readAvailable (context : USize) (inputCount cursor count : Nat) :
    Option (List Nat × Nat) := do
  guard (cursor ≤ inputCount)
  guard (count ≤ inputCount - cursor)
  let mut available : List Nat := []
  let mut previous : Option Nat := none
  let mut next := cursor
  for _ in [:count] do
    let signature := (readInput context next.toUInt64).toNat
    match previous with
    | some earlier => guard (earlier < signature)
    | none => pure ()
    previous := some signature
    available := signature :: available
    next := next + 1
  return (available.reverse, next)

@[export kswiftk_lean_klib_lambda_captures_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 6 then
    return failure
  let hasRoot := (readInput context 0).toNat
  let root := (readInput context 1).toNat
  let nodeCount := (readInput context 2).toNat
  let edgeCount := (readInput context 3).toNat
  let referenceCount := (readInput context 4).toNat
  let availableCount := (readInput context 5).toNat
  if hasRoot > 1 || nodeCount == 0 then
    return failure
  if hasRoot == 1 && !(root + 1 < nodeCount) then
    return failure
  let some (edges, afterEdges) := readEdges context count 6 edgeCount nodeCount | return failure
  let some (refs, afterRefs) := readReferences context count afterEdges referenceCount nodeCount | return failure
  let some (available, afterAvailable) := readAvailable context count afterRefs availableCount | return failure
  if afterAvailable != count then
    return failure
  if hasRoot == 0 then
    return 0
  let captures := captureSignatures nodeCount root edges refs available
  let mut written : UInt64 := 0
  for signature in captures do
    writeOutput context written signature.toUInt64
    written := written + 1
  return written

end ParserProofs.Runtime.KlibLambdaCapturesFFI
