namespace ParserProofs.NestedCallTypeContainment

inductive TypeTag where
  | other
  | nothing
  | error
  deriving BEq, DecidableEq

structure Node where
  tag : TypeTag
  childCount : Nat

@[specialize] def contains [Monad m] (readNode : α → m Node) (readChild : α → Nat → m (Option α))
    (target : TypeTag) : Nat → α → m Bool
  | 0, _ => pure false
  | remaining + 1, type => do
    let node ← readNode type
    if node.tag == target then
      return true
    if remaining == 0 then
      return false
    for index in [:node.childCount] do
      if let some child ← readChild type index then
        if ← contains readNode readChild target remaining child then
          return true
    return false

def budget (depth : Int) : Nat :=
  (8 - depth).toNat

theorem contains_at_cutoff [Monad m] (readNode : α → m Node)
    (readChild : α → Nat → m (Option α)) (target : TypeTag) (type : α) :
    contains readNode readChild target (budget 8) type = pure false := rfl

end ParserProofs.NestedCallTypeContainment
