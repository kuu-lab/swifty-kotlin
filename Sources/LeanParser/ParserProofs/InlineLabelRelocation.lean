import Init.Data.List.Nat.Range
import Init.Data.List.Sort.Lemmas

namespace ParserProofs.InlineLabelRelocation

structure Plan where
  entries : List (Nat × Nat)
  nextLabel : Nat

/-- The caller has already reserved every label below `first`. The source
labels are distinct KIR label IDs, encoded in signed order by the bridge. -/
def plan (sources : List Nat) (first limit : Nat) : Option Plan :=
  let nextLabel := first + sources.length
  if nextLabel ≤ limit then
    some ⟨(sources.mergeSort (· ≤ ·)).zipIdx first, nextLabel⟩
  else none

def Plan.rewriteTarget (p : Plan) (source : Nat) : Nat :=
  (p.entries.lookup source).getD source

private theorem lookup_mem {entries : List (Nat × Nat)}
    (h : List.lookup source entries = some target) :
    (source, target) ∈ entries := by
  obtain ⟨before, after, rfl, _⟩ := List.lookup_eq_some_iff.mp h
  simp

theorem allocation_injective (h : plan sources first limit = some p)
    (ha : p.entries.lookup a = some target) (hb : p.entries.lookup b = some target) :
    a = b := by
  simp only [plan] at h
  split at h
  · cases h
    have ha' := lookup_mem ha
    have hb' := lookup_mem hb
    rw [List.mem_zipIdx_iff_le_and_getElem?_sub] at ha' hb'
    exact Option.some.inj (ha'.2.symm.trans hb'.2)
  · contradiction

theorem allocated_target_in_range (h : plan sources first limit = some p)
    (ha : p.entries.lookup source = some target) :
    first ≤ target ∧ target < p.nextLabel ∧ p.nextLabel ≤ limit := by
  simp only [plan] at h
  split at h
  · rename_i fits
    cases h
    have entry := lookup_mem ha
    refine ⟨List.le_snd_of_mem_zipIdx entry, ?_, fits⟩
    simpa using List.snd_lt_add_of_mem_zipIdx entry
  · contradiction

theorem plan_covers_source (h : plan sources first limit = some p) (hs : source ∈ sources) :
    ∃ target, p.entries.lookup source = some target := by
  simp only [plan] at h
  split at h
  · cases h
    have present : source ∈ (List.zipIdx (sources.mergeSort (· ≤ ·)) first).map Prod.fst := by
      simpa [List.zipIdx_map_fst] using hs
    obtain ⟨entry, he, rfl⟩ := List.mem_map.mp present
    cases e : ((sources.mergeSort (· ≤ ·)).zipIdx first).lookup entry.1 with
    | none => simpa using List.lookup_eq_none_iff.mp e entry he
    | some target => exact ⟨target, rfl⟩
  · contradiction

/-- Applying the plan to a reference stream rewrites every occurrence of a
source label to its allocated target, including repeated references. -/
theorem all_references_relocate (h : plan sources first limit = some p) (hs : source ∈ sources) :
    ∃ target, p.entries.lookup source = some target ∧
      ∀ (references : List Nat) (i : Nat), references[i]? = some source →
        (references.map p.rewriteTarget)[i]? = some target := by
  obtain ⟨target, ht⟩ := plan_covers_source h hs
  exact ⟨target, ht, fun references i hi => by simp [List.getElem?_map, hi, Plan.rewriteTarget, ht]⟩

end ParserProofs.InlineLabelRelocation
