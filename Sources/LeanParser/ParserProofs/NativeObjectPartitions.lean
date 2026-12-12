import Std

namespace ParserProofs.NativeObjectPartitions

def positiveCost (value : Int) : Nat :=
  max 1 value.toNat

def partitionCount (count workers totalCost budget : Nat) : Nat :=
  if workers = 0 then 0 else min count (max workers ((totalCost + budget - 1) / budget))

private def heavierFirst (leftCost leftIndex rightCost rightIndex : Nat) : Bool :=
  leftCost > rightCost || (leftCost == rightCost && leftIndex ≤ rightIndex)

private structure Bucket where
  load : Nat := 0
  members : List Nat := []
  deriving Inhabited

private def leastLoaded (buckets : Array Bucket) : Nat := Id.run do
  let mut target := 0
  let mut load := (buckets[0]!).load
  for candidate in [1:buckets.size] do
    let candidateLoad := (buckets[candidate]!).load
    if candidateLoad < load then
      target := candidate
      load := candidateLoad
  return target

def plan (weights : List Int) (workers budget : Int) : List (List Nat) := Id.run do
  let costs := weights.map positiveCost
  let count := partitionCount costs.length workers.toNat (costs.foldl (· + ·) 0) (positiveCost budget)
  if count == 0 then return []
  let heaviestFirst := costs.zipIdx.mergeSort fun (leftCost, leftIndex) (rightCost, rightIndex) =>
    heavierFirst leftCost leftIndex rightCost rightIndex
  let mut buckets := Array.replicate count ({} : Bucket)
  for (cost, index) in heaviestFirst do
    let target := leastLoaded buckets
    buckets := buckets.modify target fun bucket => ⟨bucket.load + cost, index :: bucket.members⟩
  let claimOrder := buckets.toList.zipIdx.mergeSort fun (left, leftIndex) (right, rightIndex) =>
    heavierFirst left.load leftIndex right.load rightIndex
  return claimOrder.map fun (bucket, _) => bucket.members.mergeSort

theorem positiveCost_pos (value : Int) : 0 < positiveCost value := by
  unfold positiveCost
  omega

theorem partitionCount_le_count (count workers totalCost budget : Nat) :
    partitionCount count workers totalCost budget ≤ count := by
  unfold partitionCount
  split <;> omega

theorem partitionCount_pos {count workers totalCost budget : Nat} (hasWeights : 0 < count)
    (hasWorkers : 0 < workers) : 0 < partitionCount count workers totalCost budget := by
  unfold partitionCount
  split <;> omega

end ParserProofs.NativeObjectPartitions
