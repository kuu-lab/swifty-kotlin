import ParserProofs.NominalLayoutOrder

namespace ParserProofs.TypeVariableSearch

structure Node where
  isMappedParameter : Bool := false
  isCaptured : Bool := false
  children : List Nat := []

def Node.isMatch (node : Node) : Bool :=
  node.isMappedParameter && !node.isCaptured

theorem Node.isMatch_iff (node : Node) :
    node.isMatch = true ↔ node.isMappedParameter = true ∧ node.isCaptured = false := by
  simp [isMatch]

@[specialize] def containsWith [Monad m] (load : Nat → m Node) (root : UInt32) : m Bool := do
  let edges (id : Nat) : ExceptT Unit m (List Nat) := do
    let node ← liftM (load id)
    if node.isMatch then throw ()
    return node.children
  -- Every node identifier is a 32-bit TypeID, so these bounds cannot truncate the walk.
  let result ← (NominalLayoutOrder.planWith edges (fun _ _ => pure ())
    [root.toNat] UInt32.size UInt32.size).run
  return match result with
  | .error () => true
  | .ok _ => false

end ParserProofs.TypeVariableSearch
