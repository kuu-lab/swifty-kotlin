set_option warningAsError true

/-!
# Extension shadow filter

Models `shadowFilteredExtensionCandidates` in
`CallTypeChecker+ExtensionCallCandidatesAndFallback.swift`: a bundled or
imported stdlib extension candidate is suppressed only when the candidate
list also carries a user-side (non-bundled) twin whose callable signature
matches exactly.

Every compared component is an opaque equality token interned by the Swift
caller, because the filter only ever tests components for equality:

- `id` — symbol identity. Two entries with the same identity never suppress
  each other, which is what keeps duplicate entries of one symbol alive.
- `fqName` — fully qualified name of the declaring symbol.
- `receiver` / `params` / `returnType` — receiver type, parameter type list,
  and return type of the signature.
- `typeParamArity` — number of type parameters.
- `isSuspend` — suspend modifier.
- `isBundled` — bundled or imported stdlib provenance, computed host-side.
- `signaturePresent` — both the symbol and its function signature were
  resolved; a missing signature can never match, mirroring the `guard`
  short-circuit in `sameCallableSignature`.
-/

namespace ParserProofs.ExtensionShadowFilter

structure ShadowCandidate where
  id : Nat
  fqName : Nat
  receiver : Nat
  params : Nat
  returnType : Nat
  typeParamArity : Nat
  isSuspend : Bool
  isBundled : Bool
  signaturePresent : Bool
  deriving Repr, DecidableEq

/-- Mirror of `sameCallableSignature`: both sides must carry a resolved
    signature and every compared component must match exactly. -/
def sameSignature (a b : ShadowCandidate) : Bool :=
  a.signaturePresent && b.signaturePresent &&
    a.fqName == b.fqName && a.receiver == b.receiver &&
    a.params == b.params && a.returnType == b.returnType &&
    a.typeParamArity == b.typeParamArity && a.isSuspend == b.isSuspend

/-- A user-side twin of `c`: a different symbol identity that is not bundled
    and shares the exact callable signature. -/
def isUserTwin (c other : ShadowCandidate) : Bool :=
  other.id != c.id && other.isBundled == false && sameSignature c other

def hasUserTwin (candidates : List ShadowCandidate) (c : ShadowCandidate) : Bool :=
  candidates.any fun other => isUserTwin c other

/-- Mirror of the outer `filter`: non-bundled candidates always survive;
    bundled candidates survive only when no user-side twin is present. -/
def keep (candidates : List ShadowCandidate) (c : ShadowCandidate) : Bool :=
  !c.isBundled || !hasUserTwin candidates c

def shadowFilter (candidates : List ShadowCandidate) : List ShadowCandidate :=
  candidates.filter (keep candidates)

/-- Positions of the surviving candidates, pairing each entry with its index
    before filtering so duplicates keep their distinct positions. -/
def survivorIndices (candidates : List ShadowCandidate) : List Nat :=
  (candidates.zipIdx.filter fun pair => keep candidates pair.1).map Prod.snd

theorem sameSignature_iff (a b : ShadowCandidate) :
    sameSignature a b = true ↔
      a.signaturePresent = true ∧ b.signaturePresent = true ∧
      a.fqName = b.fqName ∧ a.receiver = b.receiver ∧
      a.params = b.params ∧ a.returnType = b.returnType ∧
      a.typeParamArity = b.typeParamArity ∧ a.isSuspend = b.isSuspend := by
  unfold sameSignature
  simp only [Bool.and_eq_true, beq_iff_eq]
  constructor
  · intro h
    exact ⟨h.1.1.1.1.1.1.1, h.1.1.1.1.1.1.2, h.1.1.1.1.1.2, h.1.1.1.1.2,
      h.1.1.1.2, h.1.1.2, h.1.2, h.2⟩
  · intro h
    exact ⟨⟨⟨⟨⟨⟨⟨h.1, h.2.1⟩, h.2.2.1⟩, h.2.2.2.1⟩, h.2.2.2.2.1⟩, h.2.2.2.2.2.1⟩, h.2.2.2.2.2.2.1⟩, h.2.2.2.2.2.2.2⟩

private theorem sameSignature_symm_true (a b : ShadowCandidate)
    (h : sameSignature a b = true) : sameSignature b a = true := by
  obtain ⟨siga, sigb, fq, recv, params, ret, arity, susp⟩ := (sameSignature_iff a b).mp h
  exact (sameSignature_iff b a).mpr ⟨sigb, siga, fq.symm, recv.symm, params.symm, ret.symm, arity.symm, susp.symm⟩

theorem sameSignature_comm (a b : ShadowCandidate) :
    sameSignature a b = sameSignature b a := by
  cases ha : sameSignature a b <;> cases hb : sameSignature b a
  · rfl
  · have derived := sameSignature_symm_true b a hb
    rw [ha] at derived
    exact Bool.noConfusion derived
  · have derived := sameSignature_symm_true a b ha
    rw [hb] at derived
    exact Bool.noConfusion derived
  · rfl

theorem sameSignature_false_of_missing_signature (a b : ShadowCandidate)
    (h : a.signaturePresent = false ∨ b.signaturePresent = false) :
    sameSignature a b = false := by
  unfold sameSignature
  rcases h with h | h <;> simp [h]

theorem isUserTwin_requires_distinct_id (c other : ShadowCandidate)
    (h : isUserTwin c other = true) : other.id ≠ c.id := by
  unfold isUserTwin at h
  simp only [Bool.and_eq_true, bne_iff_ne] at h
  exact h.1.1

theorem isUserTwin_requires_user_provenance (c other : ShadowCandidate)
    (h : isUserTwin c other = true) : other.isBundled = false := by
  unfold isUserTwin at h
  simp only [Bool.and_eq_true, beq_iff_eq] at h
  exact h.1.2

/-- Non-bundled candidates are never suppressed. -/
theorem mem_shadowFilter_of_not_bundled (candidates : List ShadowCandidate) (c : ShadowCandidate)
    (mem : c ∈ candidates) (notBundled : c.isBundled = false) :
    c ∈ shadowFilter candidates := by
  unfold shadowFilter
  rw [List.mem_filter]
  exact ⟨mem, by simp [keep, notBundled]⟩

/-- A bundled candidate survives exactly when no user-side twin exists in
    the candidate list. -/
theorem mem_shadowFilter_iff_bundled (candidates : List ShadowCandidate) (c : ShadowCandidate)
    (mem : c ∈ candidates) (bundled : c.isBundled = true) :
    c ∈ shadowFilter candidates ↔ hasUserTwin candidates c = false := by
  unfold shadowFilter
  rw [List.mem_filter]
  constructor
  · intro h
    have kept := h.2
    simp only [keep, bundled, Bool.not_true, Bool.false_or] at kept
    simpa using kept
  · intro noTwin
    exact ⟨mem, by simp [keep, bundled, noTwin]⟩

/-- Candidate order and duplicates are preserved verbatim: the output is a
    sublist of the input, so no entry is reordered, duplicated away, or
    invented. -/
theorem shadowFilter_sublist (candidates : List ShadowCandidate) :
    List.Sublist (shadowFilter candidates) candidates :=
  List.filter_sublist

theorem shadowFilter_length_le (candidates : List ShadowCandidate) :
    (shadowFilter candidates).length ≤ candidates.length :=
  (shadowFilter_sublist candidates).length_le

/-- A lone candidate can never suppress itself: suppression requires a
    different symbol identity, so singleton lists survive unchanged. -/
theorem shadowFilter_singleton (c : ShadowCandidate) :
    shadowFilter [c] = [c] := by
  unfold shadowFilter
  suffices keep [c] c = true by simp [this]
  cases hb : c.isBundled with
  | false => simp [keep, hb]
  | true =>
    simp only [keep, hb, Bool.not_true, Bool.false_or, Bool.not_eq_true]
    simp [hasUserTwin, isUserTwin]

theorem shadowFilter_nil : shadowFilter [] = [] := rfl

/-- Entries sharing the candidate's own symbol identity never form a twin,
    even when they are user-side and signature-identical: duplicate entries
    of one symbol do not suppress each other. -/
theorem not_userTwin_of_same_id (c other : ShadowCandidate) (sameId : other.id = c.id) :
    isUserTwin c other = false := by
  unfold isUserTwin
  simp [sameId]

/-- Positions reported by `survivorIndices` are exactly the positions whose
    entry survives the value-level filter. -/
theorem mem_survivorIndices_iff (candidates : List ShadowCandidate) (i : Nat) :
    i ∈ survivorIndices candidates ↔
      ∃ c, candidates[i]? = some c ∧ keep candidates c = true := by
  unfold survivorIndices
  simp only [List.mem_map, List.mem_filter, Prod.exists]
  constructor
  · intro h
    obtain ⟨c, j, ⟨inZip, kept⟩, eq⟩ := h
    have lookup : candidates[j]? = some c := List.mk_mem_zipIdx_iff_getElem?.mp inZip
    exact eq ▸ ⟨c, lookup, kept⟩
  · intro h
    obtain ⟨c, lookup, kept⟩ := h
    have inZip : (c, i) ∈ candidates.zipIdx := List.mk_mem_zipIdx_iff_getElem?.mpr lookup
    exact ⟨c, i, ⟨inZip, kept⟩, rfl⟩

theorem survivorIndices_complete (candidates : List ShadowCandidate) (i : Nat) (c : ShadowCandidate)
    (lookup : candidates[i]? = some c) (kept : keep candidates c = true) :
    i ∈ survivorIndices candidates :=
  (mem_survivorIndices_iff candidates i).mpr ⟨c, lookup, kept⟩

/-- Index order is preserved and strictly ascending: the indices form a
    sublist of `range length`, which is strictly increasing. -/
theorem survivorIndices_sublist_range (candidates : List ShadowCandidate) :
    List.Sublist (survivorIndices candidates) (List.range candidates.length) := by
  unfold survivorIndices
  have sub : List.Sublist (candidates.zipIdx.filter fun pair => keep candidates pair.1) candidates.zipIdx :=
    List.filter_sublist
  have mapped := sub.map Prod.snd
  simpa [List.range_eq_range'] using mapped

theorem survivorIndices_strictlyAscending (candidates : List ShadowCandidate) :
    List.Pairwise (· < ·) (survivorIndices candidates) :=
  List.pairwise_lt_range.sublist (survivorIndices_sublist_range candidates)

/-- Applying the survivor indices pointwise reproduces the value-level
    filter exactly, so the index transport cannot drift from the proved
    filtering rule. -/
theorem zipIdx_filtered_fst_eq_shadowFilter (candidates : List ShadowCandidate) :
    (candidates.zipIdx.filter (fun pair => keep candidates pair.1)).map Prod.fst =
      shadowFilter candidates := by
  unfold shadowFilter
  change (candidates.zipIdx.filter ((keep candidates) ∘ Prod.fst)).map Prod.fst =
    candidates.filter (keep candidates)
  rw [← List.filter_map]
  simp

end ParserProofs.ExtensionShadowFilter
