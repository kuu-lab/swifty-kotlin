/-
Record-shaped KType enclosing argument order plan for the generated word
binding. Input: the per-owner type parameter counts walking the enclosing
owners from the innermost outward, then the flattened enclosing type argument
count. Output: the storage positions in reflection order — one per storage
element, all in bounds and pairwise distinct by `indexPlan_perm`,
`indexPlan_length`, `indexPlan_mem_lt`, and `indexPlan_nodup`.
-/
import ParserProofs.KTypeEnclosingArgumentOrder

namespace ParserProofs.Runtime.KTypeEnclosingArgumentOrder

open ParserProofs.KTypeEnclosingArgumentOrder

structure PlanInput where
  ownerArities : Array UInt64
  enclosingArgumentCount : UInt64

structure PlanResult where
  order : Array UInt64

-- @describe word
def run (input : PlanInput) : PlanResult :=
  let arities := input.ownerArities.toList.map UInt64.toNat
  let plan := indexPlan arities input.enclosingArgumentCount.toNat
  ⟨(plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.KTypeEnclosingArgumentOrder
