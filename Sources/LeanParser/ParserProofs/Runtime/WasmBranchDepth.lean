set_option warningAsError true

namespace ParserProofs.Runtime.WasmBranchDepth

@[extern "kswiftk_lean_read_wasm_branch_label"]
opaque readActiveLabel (context index : USize) : UInt32

def search (reader : Nat → UInt32) (target : UInt32) : Nat → Nat → Option Nat
  | 0, _ => none
  | Nat.succ count, depth =>
    if reader count = target then some depth
    else search reader target count (depth + 1)

def branchDepth (reader : Nat → UInt32) (count : Nat) (target : UInt32) : Option Nat :=
  search reader target count 0

theorem searchNoneOfNoMatches
    (reader : Nat → UInt32) (target : UInt32) (count depth : Nat)
    (absent : ∀ index, index < count → reader index ≠ target) :
    search reader target count depth = none := by
  induction count generalizing depth with
  | zero => rfl
  | succ count ih =>
    change (if reader count = target then some depth else search reader target count (depth + 1)) = none
    rw [ite_eq_right (absent count (by omega))]
    apply ih (depth + 1)
    intro index beforeEnd
    exact absent index (by omega)

theorem searchFoundIsNearest
    (reader : Nat → UInt32) (target : UInt32) :
    ∀ count depth result,
      search reader target count depth = some result →
      ∃ index, index < count ∧ index + result + 1 = count + depth ∧ reader index = target ∧
        ∀ inner, index < inner → inner < count → reader inner ≠ target := by
  intro count
  induction count with
  | zero =>
    intro depth result found
    simp [search] at found
  | succ count ih =>
    intro depth result found
    change (if reader count = target then some depth else search reader target count (depth + 1)) = some result at found
    by_cases atEnd : reader count = target
    · simp [atEnd] at found
      subst result
      refine ⟨count, by omega, by omega, atEnd, ?_⟩
      intro inner afterMatch beforeEnd
      omega
    · rw [ite_eq_right atEnd] at found
      obtain ⟨index, beforeEnd, position, matched, nearest⟩ := ih (depth + 1) result found
      refine ⟨index, by omega, by omega, matched, ?_⟩
      intro inner afterMatch beforeEnd
      by_cases isLast : inner = count
      · subst inner
        exact atEnd
      · exact nearest inner afterMatch (by omega)

theorem branchDepthMissing
    (reader : Nat → UInt32) (count : Nat) (target : UInt32)
    (absent : ∀ index, index < count → reader index ≠ target) :
    branchDepth reader count target = none := by
  exact searchNoneOfNoMatches reader target count 0 absent

theorem branchDepthUsesInnermostMatch
    (reader : Nat → UInt32) (count : Nat) (target : UInt32) (depth : Nat)
    (found : branchDepth reader count target = some depth) :
    ∃ index, index < count ∧ index + depth + 1 = count ∧ reader index = target ∧
      ∀ inner, index < inner → inner < count → reader inner ≠ target := by
  exact searchFoundIsNearest reader target count 0 depth found

@[export kswiftk_lean_wasm_branch_depth]
def branchDepthFrom (context count : USize) (target : UInt32) : UInt64 :=
  match branchDepth (fun index => readActiveLabel context index.toUSize) count.toNat target with
  | none => 0
  | some depth => depth.toUInt64 + 1

end ParserProofs.Runtime.WasmBranchDepth
