import Init.Data.List.Sort.Lemmas

namespace ParserProofs.JVMAnnotationProxyOrder

def javaStringHash (units : List UInt16) : UInt32 :=
  units.foldl (fun hash unit => hash * 31 + unit.toUInt32) 0

def spread (hash : UInt32) : UInt32 :=
  hash ^^^ (hash >>> 16)

def tableCapacity (defaultCount : Nat) : Nat := Id.run do
  let mut capacity := 1
  while defaultCount > capacity * 3 / 4 do
    capacity := capacity * 2
  return capacity

private def bucket (capacity : Nat) (units : List UInt16) : Nat :=
  (spread (javaStringHash units)).toNat % capacity

private def memberKey (capacity : Nat) (name : Option (List UInt16)) : Nat :=
  match name with
  | some units => bucket capacity units
  | none => capacity

private def indexedMembers (names : List (Option (List UInt16))) : List (Nat × Nat) :=
  let capacity := tableCapacity (names.countP Option.isSome)
  names.zipIdx.map fun (name, index) => (memberKey capacity name, index)

private def bucketLE (a b : Nat × Nat) : Bool :=
  a.1 ≤ b.1

-- Doubling splits each old bucket by the next hash bit while preserving its
-- insertion order. With the final capacity, a stable sort gives the same order.
-- Required members use a key above every bucket and retain declaration order.
def memberOrder (names : List (Option (List UInt16))) : List Nat :=
  ((indexedMembers names).mergeSort bucketLE).map Prod.snd

theorem memberOrder_permutation (names : List (Option (List UInt16))) :
    (memberOrder names).Perm (names.zipIdx.map Prod.snd) := by
  simpa [memberOrder, indexedMembers, List.map_map, Function.comp_def] using
    (List.mergeSort_perm (indexedMembers names) bucketLE).map Prod.snd

theorem memberOrder_preserves_equal_key_order {names : List (Option (List UInt16))}
    {a b : Nat × Nat} (sameKey : a.1 = b.1) (inDeclarationOrder : List.Sublist [a, b] (indexedMembers names)) :
    List.Sublist [a.2, b.2] (memberOrder names) := by
  have stable := List.pair_sublist_mergeSort (le := bucketLE)
    (by
      intro x y z xy yz
      simp only [bucketLE, decide_eq_true_eq] at *
      exact Nat.le_trans xy yz)
    (by intro x y; simpa [bucketLE, Bool.or_eq_true] using Nat.le_total x.1 y.1)
    (by simp [bucketLE, sameKey]) inDeclarationOrder
  exact stable.map Prod.snd

end ParserProofs.JVMAnnotationProxyOrder
