import Init.Data.List.Nat.Range
import Init.Data.List.Sort
import Init.Omega

set_option warningAsError true

/-!
# Android resource overlay planning

This is the pure planning half of `AndroidResourceLink.run`. The host still
performs manifest merging, file-system validation, compilation, and tool
execution; this module decides the order and shape of the resource inputs:

- dependency resources are overlaid before the libraries that depend on them
  (the resolver passes dependents first, so positions are reversed);
- the app's resources are the final resource input;
- app resources are a positional base input only when there are no library
  overlays, and `-R` overlays otherwise;
- `R` classes are generated when either library or app resources exist;
- extra library package names are deduplicated, the app package is removed,
  and the rest are ordered lexicographically by their UTF-8 comparison keys.
-/

namespace ParserProofs.AndroidResourceOverlay

abbrev AOBytes := List Nat

inductive AOAppResourceInput where
  | none
  | base
  | overlay
  deriving Repr, DecidableEq

structure AOIndexedPackage where
  key : AOBytes
  index : Nat
  deriving Repr, DecidableEq

instance : BEq AOIndexedPackage where
  beq lhs rhs := lhs.key == rhs.key

structure AOPlan where
  resourceInputOrder : List Nat
  appResourceInput : AOAppResourceInput
  generatesR : Bool
  extraPackageIndices : List Nat
  deriving Repr, DecidableEq

/-- Library compile and overlay positions. Maven resolution lists dependents
    before their dependencies, so aapt2 overlays consume the reverse order. -/
def aoReversePositions (count : Nat) : List Nat :=
  (List.range count).reverse

/-- The resource inputs in link order. `count` is the application marker: all
    library positions are below it, so placing it after the reversed library
    positions makes the app the final resource input. -/
def aoResourceInputOrder (count : Nat) (hasAppResources : Bool) : List Nat :=
  aoReversePositions count ++ if hasAppResources then [count] else []

def aoAppResourceInput (libraryCount : Nat) (hasAppResources : Bool) : AOAppResourceInput :=
  if !hasAppResources then
    .none
  else if libraryCount == 0 then
    .base
  else
    .overlay

def aoPackagesWithPositions (libraries : List (Option AOBytes)) : List AOIndexedPackage :=
  libraries.zipIdx.filterMap fun entry =>
    match entry.1 with
    | some key => some ⟨key, entry.2⟩
    | none => none

/-- Non-strict lexicographic ordering of UTF-8 byte values. -/
def aoByteLE : AOBytes → AOBytes → Bool
  | [], _ => true
  | _ :: _, [] => false
  | x :: xs, y :: ys =>
    if x == y then aoByteLE xs ys else x < y

def aoPackageEntryLE (lhs rhs : AOIndexedPackage) : Bool :=
  aoByteLE lhs.key rhs.key

theorem aoByteLE_trans (xs ys zs : AOBytes) :
    aoByteLE xs ys → aoByteLE ys zs → aoByteLE xs zs := by
  induction xs generalizing ys zs with
  | nil => intro _ _; simp [aoByteLE]
  | cons x xs ih =>
    cases ys with
    | nil => intro xy _; simp [aoByteLE] at xy
    | cons y ys =>
      cases zs with
      | nil => intro _ yz; simp [aoByteLE] at yz
      | cons z zs =>
        intro xy yz
        by_cases exy : x = y
        · subst y
          by_cases exz : x = z
          · subst z
            simp [aoByteLE] at xy yz ⊢
            exact ih ys zs xy yz
          · simp [aoByteLE, exz] at yz ⊢
            exact yz
        · have xlt : x < y := by simpa [aoByteLE, exy] using xy
          have xltz : x < z := by
            by_cases eyz : y = z
            · subst z
              exact xlt
            · have ylt : y < z := by simpa [aoByteLE, eyz] using yz
              exact Nat.lt_trans xlt ylt
          have exz : x ≠ z := by omega
          simp [aoByteLE, exz, xltz]

theorem aoByteLE_total (xs ys : AOBytes) : aoByteLE xs ys || aoByteLE ys xs := by
  induction xs generalizing ys with
  | nil => cases ys <;> simp [aoByteLE]
  | cons x xs ih =>
    cases ys with
    | nil => simp [aoByteLE]
    | cons y ys =>
      rw [Bool.or_eq_true]
      by_cases equal : x = y
      · subst y
        have hrec := ih ys
        rw [Bool.or_eq_true] at hrec
        rcases hrec with forward | backward
        · left
          simpa [aoByteLE] using forward
        · right
          simpa [aoByteLE] using backward
      · have lt_or_gt : x < y ∨ y < x := by omega
        rcases lt_or_gt with forward | backward
        · left
          simp [aoByteLE, equal, forward]
        · right
          have ne : y ≠ x := fun h => equal h.symm
          simp [aoByteLE, ne, backward]

def aoSortedPackageEntries (entries : List AOIndexedPackage) : List AOIndexedPackage :=
  entries.mergeSort aoPackageEntryLE

def aoExtraPackageIndices (libraries : List (Option AOBytes)) (appPackage : AOBytes) : List Nat :=
  let deduplicated := (aoPackagesWithPositions libraries).eraseDups
  let withoutApp := deduplicated.filter fun entry => entry.key != appPackage
  (aoSortedPackageEntries withoutApp).map AOIndexedPackage.index

def aoPlan (libraries : List (Option AOBytes)) (appPackage : AOBytes) (hasAppResources : Bool) : AOPlan :=
  let count := libraries.length
  ⟨aoResourceInputOrder count hasAppResources,
   aoAppResourceInput count hasAppResources,
   count != 0 || hasAppResources,
   aoExtraPackageIndices libraries appPackage⟩

theorem aoResourceInputOrder_app_is_last (count : Nat) :
    (aoResourceInputOrder count true).getLast? = some count := by
  simp [aoResourceInputOrder]

theorem aoResourceInputOrder_without_app_is_reverse (count : Nat) :
    aoResourceInputOrder count false = (List.range count).reverse := by
  simp [aoResourceInputOrder, aoReversePositions]

theorem aoResourceInputOrder_app_length (count : Nat) :
    (aoResourceInputOrder count true).length = count + 1 := by
  simp [aoResourceInputOrder, aoReversePositions]

theorem aoResourceInputOrder_nodup (count : Nat) (hasAppResources : Bool) :
    (aoResourceInputOrder count hasAppResources).Nodup := by
  unfold aoResourceInputOrder aoReversePositions
  have hreverse : (List.range count).reverse.Nodup := by
    rw [List.Nodup, List.pairwise_reverse]
    exact List.nodup_range.imp fun different => Ne.symm different
  cases hasAppResources
  · simpa using hreverse
  · rw [List.Nodup, List.pairwise_append]
    refine ⟨hreverse, by simp, ?_⟩
    intro a aMem b bMem
    simp at bMem
    have bIsApp : b = count := by simpa using bMem
    subst b
    have inRange : a ∈ List.range count := by simpa using aMem
    exact Nat.ne_of_lt (List.mem_range.mp inRange)

theorem aoAppResourceInput_overlay_iff (libraryCount : Nat) (hasAppResources : Bool) :
    aoAppResourceInput libraryCount hasAppResources = .overlay ↔
      hasAppResources = true ∧ libraryCount ≠ 0 := by
  unfold aoAppResourceInput
  cases hasAppResources <;> cases libraryCount <;> simp

theorem aoAppResourceInput_base_iff (libraryCount : Nat) (hasAppResources : Bool) :
    aoAppResourceInput libraryCount hasAppResources = .base ↔
      hasAppResources = true ∧ libraryCount = 0 := by
  unfold aoAppResourceInput
  cases hasAppResources <;> cases libraryCount <;> simp

theorem aoAppResourceInput_none_iff (libraryCount : Nat) (hasAppResources : Bool) :
    aoAppResourceInput libraryCount hasAppResources = .none ↔ hasAppResources = false := by
  unfold aoAppResourceInput
  cases hasAppResources <;> cases libraryCount <;> simp

theorem aoSortedPackageEntries_sorted (entries : List AOIndexedPackage) :
    (aoSortedPackageEntries entries).Pairwise (fun lhs rhs => aoPackageEntryLE lhs rhs = true) := by
  unfold aoSortedPackageEntries
  apply List.sorted_mergeSort
  · intro lhs mid rhs lhsMid midRhs
    exact aoByteLE_trans lhs.key mid.key rhs.key lhsMid midRhs
  · intro lhs rhs
    exact aoByteLE_total lhs.key rhs.key

theorem aoSortedPackageEntries_perm (entries : List AOIndexedPackage) :
    List.Perm (aoSortedPackageEntries entries) entries := by
  unfold aoSortedPackageEntries
  exact List.mergeSort_perm entries aoPackageEntryLE

end ParserProofs.AndroidResourceOverlay
