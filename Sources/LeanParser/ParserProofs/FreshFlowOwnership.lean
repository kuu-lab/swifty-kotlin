import ParserProofs.CoroutineReachability

namespace ParserProofs.FreshFlowOwnership

open CoroutineReachability (Graph reachableMask successors mark_decreases)

structure Function where
  copies : Graph
  roots : List Nat := []
  callResults : List (Nat × Nat) := []
  borrowedWrites : List Nat := []
  escapingValues : List Nat := []
  returns : List Nat := []
  hasOtherReturn : Bool := false

private def marked (mask : Array Bool) (index : Nat) : Bool :=
  mask[index]?.getD false

def Function.returnsFresh (function : Function) (freshFunctions : Array Bool) : Bool := Id.run do
  if function.hasOtherReturn || function.returns.isEmpty then return false
  let roots := function.callResults.foldl (fun roots (value, callee) =>
    if marked freshFunctions callee then value :: roots else roots) function.roots
  if roots.isEmpty then return false
  let owns := marked (reachableMask function.copies roots)
  if !function.returns.all owns || function.escapingValues.any owns
      || function.borrowedWrites.any owns then return false
  if function.callResults.any (fun (value, callee) =>
      owns value && !marked freshFunctions callee) then return false
  for source in [:function.copies.size] do
    if !owns source && (successors function.copies source).any owns then return false
  return true

private def enqueueCallers (callers : List Nat) (fresh : Array Bool)
    (pending : List Nat) (queued : Array Bool) : List Nat × Array Bool :=
  callers.foldl (fun (pending, queued) caller =>
    if marked fresh caller || marked queued caller then (pending, queued)
    else (caller :: pending, queued.setIfInBounds caller true)) (pending, queued)

private def solve (functions : Array Function) (callers : Graph) (pending : List Nat)
    (queued fresh : Array Bool) : Array Bool :=
  match pending with
  | [] => fresh
  | function :: rest =>
    let queued := queued.setIfInBounds function false
    if bound : function < fresh.size then
      if unseen : fresh[function] = false then
        if (functions[function]?).any (·.returnsFresh fresh) then
          let next := fresh.set function true
          let (pending, queued) := enqueueCallers (successors callers function) next rest queued
          solve functions callers pending queued next
        else
          solve functions callers rest queued fresh
      else
        solve functions callers rest queued fresh
    else
      solve functions callers rest queued fresh
termination_by (fresh.count false, pending.length)
decreasing_by
  · exact Prod.Lex.left _ _ (mark_decreases bound unseen)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)

def infer (functions : Array Function) (callers : Graph) (declarationOrder : List Nat) : List Nat :=
  let fresh := Array.replicate functions.size false
  let queued := declarationOrder.foldl (fun queued index => queued.setIfInBounds index true) fresh
  let result := solve functions callers declarationOrder.reverse queued fresh
  (List.range functions.size).filter (marked result)

end ParserProofs.FreshFlowOwnership
