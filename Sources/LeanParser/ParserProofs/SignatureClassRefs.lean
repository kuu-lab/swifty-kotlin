namespace ParserProofs

inductive ScanMode where
  | outside
  | inTypeVar
  | inClass
  deriving DecidableEq, Repr

structure ScanState where
  mode : ScanMode
  depth : Nat
  name : List UInt8
  stack : List (List UInt8)
  refs : List (List UInt8)
  deriving Repr

def semiB : UInt8 := 59
def colonB : UInt8 := 58
def ltB : UInt8 := 60
def dotB : UInt8 := 46
def dollarB : UInt8 := 36
def gtB : UInt8 := 62
def lB : UInt8 := 76
def tB : UInt8 := 84

@[simp] def emit (st : ScanState) (nextMode : ScanMode) : ScanState :=
  match st with
  | ⟨_, depth, name, stack, refs⟩ =>
    if name.isEmpty then ⟨nextMode, depth, [], stack, refs⟩
    else ⟨nextMode, depth, [], stack, refs ++ [name.reverse]⟩

def scanStep (st : ScanState) (c : UInt8) : ScanState :=
  match st with
  | ⟨.outside, depth, name, stack, refs⟩ =>
    if c == lB then ⟨.inClass, depth, [], name :: stack, refs⟩
    else if c == tB then ⟨.inTypeVar, depth, name, stack, refs⟩
    else if c == gtB then
      if depth == 0 then ⟨.outside, depth, name, stack, refs⟩
      else if depth == 1 then ⟨.inClass, 0, name, stack, refs⟩
      else ⟨.outside, depth - 1, name, stack, refs⟩
    else ⟨.outside, depth, name, stack, refs⟩
  | ⟨.inTypeVar, depth, name, stack, refs⟩ =>
    if c == semiB || c == colonB then ⟨.outside, depth, name, stack, refs⟩ else ⟨.inTypeVar, depth, name, stack, refs⟩
  | ⟨.inClass, depth, name, stack, refs⟩ =>
    if c == semiB then
      let refs' := if name.isEmpty then refs else refs ++ [name.reverse]
      ⟨.outside, depth, stack.getD 0 [], stack.drop 1, refs'⟩
    else if c == ltB then
      let refs' := if name.isEmpty then refs else refs ++ [name.reverse]
      ⟨.outside, depth + 1, name, stack, refs'⟩
    else if c == dotB then ⟨.inClass, depth, dollarB :: name, stack, refs⟩
    else ⟨.inClass, depth, c :: name, stack, refs⟩

def finalizeScan (st : ScanState) : ScanState :=
  if st.mode == .inClass then emit st .outside else st

def scanAll (bytes : List UInt8) : List (List UInt8) :=
  (finalizeScan (bytes.foldl scanStep ⟨.outside, 0, [], [], []⟩)).refs

def scanStepInv : ScanState → Prop
  | ⟨_, _, name, stack, refs⟩ =>
    (∀ c ∈ name, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB) ∧
    (∀ n ∈ stack, ∀ c ∈ n, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB) ∧
    (∀ r ∈ refs, ∀ c ∈ r, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB)

private def emptyNameInv : ∀ c' ∈ ([] : List UInt8), c' ≠ semiB ∧ c' ≠ ltB ∧ c' ≠ dotB :=
  fun _ hc' => nomatch hc'

theorem scanStep_preserves (st : ScanState) (c : UInt8) (h : scanStepInv st) : scanStepInv (scanStep st c) := by
  cases st with
  | mk mode depth name stack refs =>
    obtain ⟨hn, hs, hr⟩ := h
    unfold scanStep scanStepInv
    cases mode with
    | outside =>
      simp only
      by_cases hl : (c == lB) = true
      · simp only [hl, ite_true]
        refine ⟨emptyNameInv, ?_, hr⟩
        intro n hmem
        simp at hmem
        cases hmem with
        | inl hh =>
          subst hh
          exact hn
        | inr hh => exact hs n hh
      · simp only [hl, ite_false]
        by_cases ht : (c == tB) = true
        · simp only [ht, ite_true]
          exact ⟨hn, hs, hr⟩
        · simp only [ht, ite_false]
          by_cases hg : (c == gtB) = true
          · simp only [hg, ite_true]
            by_cases h0 : (depth == 0) = true
            · simp only [h0, ite_true]
              exact ⟨hn, hs, hr⟩
            · simp only [h0, ite_false]
              by_cases h1 : (depth == 1) = true
              · simp only [h1, ite_true]
                exact ⟨hn, hs, hr⟩
              · simp only [h1, ite_false]
                exact ⟨hn, hs, hr⟩
          · simp only [hg, ite_false]
            exact ⟨hn, hs, hr⟩
    | inTypeVar =>
      simp only
      by_cases hsb : (c == semiB || c == colonB) = true
      · simp only [hsb, ite_true]
        exact ⟨hn, hs, hr⟩
      · simp only [hsb, ite_false]
        exact ⟨hn, hs, hr⟩
    | inClass =>
      simp only
      by_cases hsb : (c == semiB) = true
      · simp only [hsb, ite_true]
        have hdrop : ∀ n ∈ stack.drop 1, ∀ c' ∈ n, c' ≠ semiB ∧ c' ≠ ltB ∧ c' ≠ dotB := by
          intro n hmem
          exact hs n (List.mem_of_mem_drop hmem)
        have hhead : ∀ c' ∈ stack.getD 0 [], c' ≠ semiB ∧ c' ≠ ltB ∧ c' ≠ dotB := by
          intro c' hc'
          cases stack with
          | nil => nomatch hc'
          | cons top rest =>
            simp [List.getD] at hc'
            exact hs top (by simp) c' hc'
        constructor
        · exact hhead
        constructor
        · exact hdrop
        · by_cases he : name.isEmpty = true
          · simp only [he, ite_true]
            exact hr
          · simp only [he, ite_false]
            intro r hmem
            simp at hmem
            cases hmem with
            | inl hh => exact hr r hh
            | inr hh =>
              subst hh
              intro c' hc'
              exact hn c' (List.mem_reverse.mp hc')
      · simp only [hsb, ite_false]
        by_cases hlt : (c == ltB) = true
        · simp only [hlt, ite_true]
          constructor
          · exact hn
          constructor
          · exact hs
          · by_cases he : name.isEmpty = true
            · simp only [he, ite_true]
              exact hr
            · simp only [he, ite_false]
              intro r hmem
              simp at hmem
              cases hmem with
              | inl hh => exact hr r hh
              | inr hh =>
                subst hh
                intro c' hc'
                exact hn c' (List.mem_reverse.mp hc')
        · simp only [hlt, ite_false]
          by_cases hd : (c == dotB) = true
          · simp only [hd, ite_true]
            refine ⟨?_, hs, hr⟩
            intro c' hc'
            simp at hc'
            cases hc' with
            | inl hh =>
              subst hh
              exact ⟨by decide, by decide, by decide⟩
            | inr hh => exact hn c' hh
          · simp only [hd, ite_false]
            refine ⟨?_, hs, hr⟩
            intro c' hc'
            simp at hc'
            cases hc' with
            | inl hh =>
              subst hh
              exact ⟨by simp_all, by simp_all, by simp_all⟩
            | inr hh => exact hn c' hh

theorem foldl_inv (init : ScanState) (h0 : scanStepInv init) :
    ∀ (bytes : List UInt8), scanStepInv (bytes.foldl scanStep init) := by
  intro bytes
  induction bytes generalizing init with
  | nil => simpa using h0
  | cons b rest ih =>
    simp only [List.foldl]
    exact ih (scanStep init b) (scanStep_preserves init b h0)

theorem emit_inv (st : ScanState) (m : ScanMode) (h : scanStepInv st) : scanStepInv (emit st m) := by
  cases st with
  | mk mode depth name stack refs =>
    obtain ⟨hn, hs, hr⟩ := h
    unfold emit scanStepInv
    simp only
    by_cases he : name.isEmpty = true
    · simp only [he, ite_true]
      exact ⟨emptyNameInv, hs, hr⟩
    · simp only [he, ite_false]
      refine ⟨emptyNameInv, hs, ?_⟩
      intro r hmem
      simp at hmem
      cases hmem with
      | inl hh => exact hr r hh
      | inr hh =>
        subst hh
        intro c' hc'
        exact hn c' (List.mem_reverse.mp hc')

theorem finalizeScan_inv (st : ScanState) (h : scanStepInv st) : scanStepInv (finalizeScan st) := by
  unfold finalizeScan
  split
  · exact emit_inv _ _ h
  · exact h

theorem output_names_have_no_signature_syntax (bytes : List UInt8) :
    ∀ r ∈ scanAll bytes, ∀ c ∈ r, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB := by
  intro r hr c hc
  have hbase : scanStepInv (bytes.foldl scanStep ⟨.outside, 0, [], [], []⟩) :=
    foldl_inv ⟨.outside, 0, [], [], []⟩ ⟨emptyNameInv, (fun _ h' => nomatch h'), (fun _ hr' => nomatch hr')⟩ bytes
  have hf := finalizeScan_inv _ hbase
  exact hf.2.2 r hr c hc

end ParserProofs
