namespace ParserProofs

inductive ScanMode where
  | outside
  | inTypeVar
  | inClass
  deriving DecidableEq, Repr

structure ScanState where
  mode : ScanMode
  name : List UInt8
  refs : List (List UInt8)
  deriving Repr

def semiB : UInt8 := 59
def colonB : UInt8 := 58
def ltB : UInt8 := 60
def dotB : UInt8 := 46
def dollarB : UInt8 := 36
def lB : UInt8 := 76
def tB : UInt8 := 84

@[simp] def emit (st : ScanState) (nextMode : ScanMode) : ScanState :=
  match st with
  | ⟨_, name, refs⟩ =>
    if name.isEmpty then ⟨nextMode, [], refs⟩
    else ⟨nextMode, [], refs ++ [name]⟩

def scanStep (st : ScanState) (c : UInt8) : ScanState :=
  match st with
  | ⟨.outside, name, refs⟩ =>
    if c == lB then ⟨.inClass, [], refs⟩
    else if c == tB then ⟨.inTypeVar, name, refs⟩
    else ⟨.outside, name, refs⟩
  | ⟨.inTypeVar, name, refs⟩ =>
    if c == semiB || c == colonB then ⟨.outside, name, refs⟩ else ⟨.inTypeVar, name, refs⟩
  | ⟨.inClass, name, refs⟩ =>
    if c == semiB then
      if name.isEmpty then ⟨.outside, [], refs⟩ else ⟨.outside, [], refs ++ [name]⟩
    else if c == ltB then
      if name.isEmpty then ⟨.outside, [], refs⟩ else ⟨.outside, [], refs ++ [name]⟩
    else if c == dotB then ⟨.inClass, name ++ [dollarB], refs⟩
    else ⟨.inClass, name ++ [c], refs⟩

def finalizeScan (st : ScanState) : ScanState :=
  if st.mode == .inClass then emit st .outside else st

def scanAll (bytes : List UInt8) : List (List UInt8) :=
  (finalizeScan (bytes.foldl scanStep ⟨.outside, [], []⟩)).refs

def scanStepInv : ScanState → Prop
  | ⟨_, name, refs⟩ =>
    (∀ c ∈ name, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB) ∧
    (∀ r ∈ refs, ∀ c ∈ r, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB)

theorem scanStep_preserves (st : ScanState) (c : UInt8) (h : scanStepInv st) : scanStepInv (scanStep st c) := by
  cases st with
  | mk mode name refs =>
    obtain ⟨hn, hr⟩ := h
    unfold scanStep
    cases mode with
    | outside =>
      simp only
      by_cases hl : (c == lB) = true
      · simp only [hl, ite_true]
        exact ⟨(fun c' hc' => nomatch hc'), hr⟩
      · simp only [hl, ite_false]
        by_cases ht : (c == tB) = true
        · simp only [ht, ite_true]
          exact ⟨hn, hr⟩
        · simp only [ht, ite_false]
          exact ⟨hn, hr⟩
    | inTypeVar =>
      simp only
      by_cases hs : (c == semiB || c == colonB) = true
      · simp only [hs, ite_true]
        exact ⟨hn, hr⟩
      · simp only [hs, ite_false]
        exact ⟨hn, hr⟩
    | inClass =>
      simp only
      by_cases hs : (c == semiB) = true
      · simp only [hs, ite_true]
        by_cases he : name.isEmpty = true
        · simp only [he, ite_true]
          exact ⟨(fun c' hc' => nomatch hc'), hr⟩
        · simp only [he, ite_false]
          constructor
          · intro c' hc'; nomatch hc'
          · intro r hmem
            simp at hmem
            cases hmem with
            | inl hh => exact hr r hh
            | inr hh =>
              subst hh
              exact hn
      · simp only [hs, ite_false]
        by_cases hlt : (c == ltB) = true
        · simp only [hlt, ite_true]
          by_cases he : name.isEmpty = true
          · simp only [he, ite_true]
            exact ⟨(fun c' hc' => nomatch hc'), hr⟩
          · simp only [he, ite_false]
            constructor
            · intro c' hc'; nomatch hc'
            · intro r hmem
              simp at hmem
              cases hmem with
              | inl hh => exact hr r hh
              | inr hh =>
                subst hh
                exact hn
        · simp only [hlt, ite_false]
          by_cases hd : (c == dotB) = true
          · simp only [hd, ite_true]
            constructor
            · intro c' hc'
              simp at hc'
              cases hc' with
              | inl hh => exact hn c' hh
              | inr hh =>
                subst hh
                exact ⟨by decide, by decide, by decide⟩
            · exact hr
          · simp only [hd, ite_false]
            constructor
            · intro c' hc'
              simp at hc'
              cases hc' with
              | inl hh => exact hn c' hh
              | inr hh =>
                subst hh
                exact ⟨by simp_all, by simp_all, by simp_all⟩
            · exact hr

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
  | mk mode name refs =>
    obtain ⟨hn, hr⟩ := h
    unfold emit scanStepInv
    simp only
    by_cases he : name.isEmpty = true
    · simp only [he, ite_true]
      exact ⟨(fun c' hc' => nomatch hc'), hr⟩
    · simp only [he, ite_false]
      constructor
      · intro c' hc'; nomatch hc'
      · intro r hmem
        simp at hmem
        cases hmem with
        | inl hh => exact hr r hh
        | inr hh =>
          subst hh
          exact hn

theorem finalizeScan_inv (st : ScanState) (h : scanStepInv st) : scanStepInv (finalizeScan st) := by
  unfold finalizeScan
  split
  · exact emit_inv _ _ h
  · exact h

theorem output_names_have_no_signature_syntax (bytes : List UInt8) :
    ∀ r ∈ scanAll bytes, ∀ c ∈ r, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB := by
  intro r hr c hc
  have hbase : scanStepInv (bytes.foldl scanStep ⟨.outside, [], []⟩) :=
    foldl_inv ⟨.outside, [], []⟩ ⟨(fun c' hc' => nomatch hc'), (fun r' hr' => nomatch hr')⟩ bytes
  have hf := finalizeScan_inv _ hbase
  exact hf.2 r hr c hc

end ParserProofs
