import ParserProofs.CoroutineReachability

namespace ParserProofs.ClassRefReceiverNullability

inductive Node where
  | leaf (nullable : Bool)
  | parameter (nullable : Bool) (bounds : List Nat)
  | intersection (parts : List Nat)

def Node.dependencies : Node → List Nat
  | .leaf _ | .parameter true _ => []
  | .parameter false bounds | .intersection bounds => bounds

def Node.forcesNonNull : Node → Bool
  | .leaf nullable => !nullable
  | _ => false

def dependencies (nodes : Array Node) : CoroutineReachability.Graph :=
  nodes.map Node.dependencies

def forcesNonNullAt (nodes : Array Node) (index : Nat) : Bool :=
  (nodes[index]?.map Node.forcesNonNull).getD false

def canBeNull (nodes : Array Node) (stable flowNonNull : Bool) : Bool :=
  !(stable && flowNonNull) &&
    !(CoroutineReachability.blockOrder (dependencies nodes)).any (forcesNonNullAt nodes)

theorem canBeNull_iff (nodes : Array Node) (stable flowNonNull : Bool) :
    canBeNull nodes stable flowNonNull = true ↔
      (stable && flowNonNull) = false ∧
        ∀ index, CoroutineReachability.Reachable (dependencies nodes) index →
          forcesNonNullAt nodes index = false := by
  cases stable <;> cases flowNonNull <;>
    simp [canBeNull, List.any_eq_true, CoroutineReachability.mem_blockOrder]

end ParserProofs.ClassRefReceiverNullability
