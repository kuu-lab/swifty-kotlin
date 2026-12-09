import ParserProofs.MangledTypeParameterIDs

namespace ParserProofs.ImportedMethodResolution

structure Shape where
  arity : UInt64
  isSuspend : Bool
  deriving BEq

structure Candidate where
  index : Nat
  symbolID : UInt64
  isIndexed : Bool
  compactShape : Option Shape
  shellShape : Option Shape

structure Signatures (m : Type → Type) where
  requested : m ByteArray
  indexed : Nat → m ByteArray
  loadShape : Nat → m (Option Shape)
  mangled : Nat → m ByteArray

private def bySymbolID (candidates : List Candidate) : List Candidate :=
  candidates.mergeSort (fun a b => a.symbolID ≤ b.symbolID)

private def firstMatch [Monad m] (candidates : List Candidate)
    (isMatch : Nat → m Bool) : m (Option Nat) := do
  for candidate in candidates do
    if ← isMatch candidate.index then
      return some candidate.index
  return none

def resolve [Monad m] (shape : Shape) (candidates : List Candidate)
    (signatures : Signatures m) : m (Option Nat) := do
  let indexed := bySymbolID (candidates.filter (fun c => c.compactShape == some shape))
  let indexedFallback := indexed.head?.map (·.index)
  let allIndexed := candidates.all (·.isIndexed)
  if allIndexed && indexed.length ≤ 1 then
    return indexedFallback

  let requested ← signatures.requested
  if allIndexed then
    if requested.isEmpty then
      return indexedFallback
    if let some exact ← firstMatch indexed (fun i => return (← signatures.indexed i).data == requested.data) then
      return some exact

  let mut loadedInInputOrder := []
  for candidate in candidates do
    if candidate.shellShape.all (· == shape) then
      if (← signatures.loadShape candidate.index) == some shape then
        loadedInInputOrder := candidate :: loadedInInputOrder
  let loaded := bySymbolID loadedInInputOrder.reverse
  if !requested.isEmpty then
    if let some exact ← firstMatch loaded (fun i => return (← signatures.mangled i).data == requested.data) then
      return some exact
    let canonical := MangledTypeParameterIDs.canonicalizeBytes requested.toList
    if let some matching ← firstMatch loaded (fun i => do
        let mangled ← signatures.mangled i
        return MangledTypeParameterIDs.canonicalizeBytes mangled.toList == canonical) then
      return some matching
    if !allIndexed then
      if let some exact ← firstMatch indexed (fun i => return (← signatures.indexed i).data == requested.data) then
        return some exact

  return (loaded.head?.map (·.index)).or indexedFallback

theorem compactSingle (shape : Shape) (candidate : Candidate)
    (signatures : Signatures Id) (indexed : candidate.isIndexed = true)
    (isMatch : (candidate.compactShape == some shape) = true) :
    resolve shape [candidate] signatures = some candidate.index := by
  simp [resolve, bySymbolID, indexed, isMatch]

end ParserProofs.ImportedMethodResolution
