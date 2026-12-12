import Std

namespace ParserProofs.ArtifactGenerationPruning

def deletionIndices (modificationTimes : List Float) (currentIndex maxGenerations : Nat)
    (now minimumAge : Float) : List Nat :=
  let eligible := modificationTimes.zipIdx.filter fun (mtime, index) =>
    index != currentIndex && minimumAge < now - mtime
  let oldestFirst := eligible.mergeSort fun a b => a.1 <= b.1
  (oldestFirst.take (modificationTimes.length - maxGenerations)).map Prod.snd

theorem deletionIndices_length_le (modificationTimes : List Float) (currentIndex maxGenerations : Nat)
    (now minimumAge : Float) :
    (deletionIndices modificationTimes currentIndex maxGenerations now minimumAge).length ≤
      modificationTimes.length - maxGenerations := by
  simp [deletionIndices, Nat.min_le_left]

theorem eligible_of_mem_deletionIndices {modificationTimes : List Float}
    {index currentIndex maxGenerations : Nat} {now minimumAge : Float}
    (h : index ∈ deletionIndices modificationTimes currentIndex maxGenerations now minimumAge) :
    ∃ mtime, (mtime, index) ∈ modificationTimes.zipIdx ∧
      index ≠ currentIndex ∧ minimumAge < now - mtime := by
  obtain ⟨⟨mtime, generationIndex⟩, selected, rfl⟩ := List.mem_map.mp h
  have eligible := List.mem_filter.mp (List.mem_mergeSort.mp (List.mem_of_mem_take selected))
  exact ⟨mtime, eligible.1, by simpa using eligible.2⟩

end ParserProofs.ArtifactGenerationPruning
