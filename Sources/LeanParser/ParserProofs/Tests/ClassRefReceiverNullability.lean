import ParserProofs.TypeAliasNullReified

namespace ParserProofs.Tests.ClassRefReceiverNullability

open ParserProofs.ClassRefReceiverNullability

example : canBeNull #[.leaf true] true true = false := by decide
example : canBeNull #[.leaf true] false true = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.leaf true] true false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.leaf false] false false = false := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false []] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter true [1], .leaf false] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false [1], .leaf true] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.intersection [1, 2], .parameter false [2], .leaf true] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.intersection [1, 2], .parameter false [], .leaf false] false false = false := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false [0]] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false [1], .parameter false [0]] false false = true := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide
example : canBeNull #[.parameter false [1], .intersection [0, 2], .leaf false] false false = false := by simp [canBeNull, dependencies, forcesNonNullAt, Node.dependencies,
    CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors] <;> decide

end ParserProofs.Tests.ClassRefReceiverNullability
