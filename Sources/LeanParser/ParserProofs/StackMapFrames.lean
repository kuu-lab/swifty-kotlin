import Init.Data.List.Sort

set_option warningAsError true

namespace ParserProofs.StackMapFrames

structure FrameDelta where
  pc : Nat
  delta : Nat
deriving Repr, DecidableEq

def sortPCs (pcs : List Nat) : List Nat :=
  pcs.mergeSort (fun a b => a ≤ b)

def encodeFrom (previous : Nat) : List Nat → List FrameDelta
  | [] => []
  | pc :: rest => ⟨pc, pc - previous - 1⟩ :: encodeFrom pc rest

private def encodeFromRev (previous : Nat) (acc : List FrameDelta) : List Nat → List FrameDelta
  | [] => acc.reverse
  | pc :: rest => encodeFromRev pc (⟨pc, pc - previous - 1⟩ :: acc) rest

private theorem encodeFromRev_eq (previous : Nat) (acc : List FrameDelta) (pcs : List Nat) :
    encodeFromRev previous acc pcs = acc.reverse ++ encodeFrom previous pcs := by
  induction pcs generalizing previous acc with
  | nil => simp [encodeFromRev, encodeFrom]
  | cons pc rest ih => simp [encodeFromRev, ih, encodeFrom, List.append_assoc]

private def encodeFromTR (previous : Nat) (pcs : List Nat) : List FrameDelta :=
  encodeFromRev previous [] pcs

@[csimp] private theorem encodeFrom_eq_encodeFromTR : @encodeFrom = @encodeFromTR := by
  funext previous pcs
  simp [encodeFromTR, encodeFromRev_eq]

def encodeSorted : List Nat → List FrameDelta
  | [] => []
  | pc :: rest => ⟨pc, pc⟩ :: encodeFrom pc rest

def encodeFrames (pcs : List Nat) : List FrameDelta :=
  encodeSorted (sortPCs pcs)

theorem encodeFrom_pcs (previous : Nat) (pcs : List Nat) :
    (encodeFrom previous pcs).map FrameDelta.pc = pcs := by
  induction pcs generalizing previous with
  | nil => rfl
  | cons pc rest ih =>
    simp [encodeFrom, ih]

theorem encodeSorted_pcs (pcs : List Nat) :
    (encodeSorted pcs).map FrameDelta.pc = pcs := by
  cases pcs with
  | nil => rfl
  | cons pc rest =>
    simp [encodeSorted, encodeFrom_pcs]

theorem sorted_sortPCs (pcs : List Nat) :
    (sortPCs pcs).Pairwise (fun a b => decide (a ≤ b) = true) := by
  unfold sortPCs
  apply List.pairwise_mergeSort
  · intro a b c h1 h2
    have ab : a ≤ b := of_decide_eq_true h1
    have bc : b ≤ c := of_decide_eq_true h2
    exact decide_eq_true (Nat.le_trans ab bc)
  · intro a b
    by_cases h : a ≤ b
    · simp [h]
    · have ba : b ≤ a := by omega
      simp [h, ba]

theorem perm_sortPCs (pcs : List Nat) : List.Perm (sortPCs pcs) pcs := by
  unfold sortPCs
  exact List.mergeSort_perm pcs _

theorem strict_sorted_sortPCs (pcs : List Nat) (unique : pcs.Nodup) :
    (sortPCs pcs).Pairwise (fun a b => a < b) := by
  have sorted := sorted_sortPCs pcs
  have nodupSorted : (sortPCs pcs).Nodup := List.Perm.nodup (perm_sortPCs pcs).symm unique
  exact List.Pairwise.imp₂ (fun a b nondecreasing different => by
    have le : a ≤ b := of_decide_eq_true nondecreasing
    omega) sorted nodupSorted

theorem encoded_pcs_perm (pcs : List Nat) :
    List.Perm ((encodeFrames pcs).map FrameDelta.pc) pcs := by
  unfold encodeFrames
  rw [encodeSorted_pcs]
  exact perm_sortPCs pcs

theorem encoded_pcs_sorted (pcs : List Nat) :
    ((encodeFrames pcs).map FrameDelta.pc).Pairwise (fun a b => decide (a ≤ b) = true) := by
  unfold encodeFrames
  rw [encodeSorted_pcs]
  exact sorted_sortPCs pcs

theorem encoded_pcs_strictly_sorted (pcs : List Nat) (unique : pcs.Nodup) :
    ((encodeFrames pcs).map FrameDelta.pc).Pairwise (fun a b => a < b) := by
  unfold encodeFrames
  rw [encodeSorted_pcs]
  exact strict_sorted_sortPCs pcs unique

theorem delta_inverse (previous pc : Nat) (ordered : previous < pc) :
    previous + (pc - previous - 1) + 1 = pc := by
  omega

theorem encoded_pcs_in_code_range (pcs : List Nat) (codeSize : Nat)
    (valid : ∀ pc ∈ pcs, pc < codeSize) :
    ∀ pc ∈ (encodeFrames pcs).map FrameDelta.pc, pc < codeSize := by
  intro pc outputPC
  have inputPC : pc ∈ pcs := (encoded_pcs_perm pcs).mem_iff.mp outputPC
  exact valid pc inputPC

end ParserProofs.StackMapFrames
