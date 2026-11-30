set_option warningAsError true

namespace WhenCoverage

theorem isSublistCoverageSpec (candidates covered : List Nat)
    (hc : List.Pairwise (· ≤ ·) candidates)
    (hn : candidates.Nodup)
    (hv : List.Pairwise (· ≤ ·) covered) :
    candidates.isSublist covered = true ↔ ∀ candidate ∈ candidates, candidate ∈ covered := by
  induction covered generalizing candidates with
  | nil =>
    cases candidates with
    | nil => simp [List.isSublist]
    | cons candidate candidates =>
      constructor
      · intro h
        cases h
      · intro hall
        have hmem := hall candidate List.mem_cons_self
        cases hmem
  | cons value coveredTail ih =>
    cases candidates with
    | nil => simp [List.isSublist]
    | cons candidate candidates =>
      have hcTail := (List.pairwise_cons.mp hc).2
      have hcHead := (List.pairwise_cons.mp hc).1
      have hnTail := (List.nodup_cons.mp hn).2
      have hnHead := (List.nodup_cons.mp hn).1
      have hvTail := (List.pairwise_cons.mp hv).2
      have hvHead := (List.pairwise_cons.mp hv).1
      by_cases heq : candidate = value
      · subst value
        have hspec :
            (∀ x ∈ candidate :: candidates, x ∈ candidate :: coveredTail) ↔
              (∀ x ∈ candidates, x ∈ coveredTail) := by
          constructor
          · intro hall x hx
            have hmem := hall x (List.mem_cons_of_mem _ hx)
            simp only [List.mem_cons] at hmem
            rcases hmem with hEq | hmem
            · subst x
              exact False.elim (hnHead hx)
            · exact hmem
          · intro hall x hx
            simp only [List.mem_cons] at hx
            rcases hx with rfl | hx
            · exact List.mem_cons_self
            · exact List.mem_cons_of_mem _ (hall _ hx)
        have hrec := ih candidates hcTail hnTail hvTail
        have hbeq : (candidate == candidate) = true := by simp
        rw [List.isSublist]
        simp only [hbeq]
        exact hrec.trans hspec.symm
      · by_cases hlt : candidate < value
        · have hnot : ¬(∀ x ∈ candidate :: candidates, x ∈ value :: coveredTail) := by
            intro hall
            have hmem := hall candidate List.mem_cons_self
            simp only [List.mem_cons] at hmem
            rcases hmem with hEq | hmem
            · exact heq hEq
            · have hvalue := hvHead candidate hmem
              omega
          have hnotTail : ¬(∀ x ∈ candidate :: candidates, x ∈ coveredTail) := by
            intro hall
            have hmem := hall candidate List.mem_cons_self
            have hvalue := hvHead candidate hmem
            omega
          have hrec := ih (candidate :: candidates) hc hn hvTail
          have hbeq : (candidate == value) = false := by simp [heq]
          rw [List.isSublist]
          simp only [hbeq]
          constructor
          · intro hsub
            exact False.elim (hnotTail (hrec.mp hsub))
          · intro hall
            exact False.elim (hnot hall)
        · have hgt : value < candidate := by omega
          have hnone : value ∉ candidate :: candidates := by
            intro hmem
            simp only [List.mem_cons] at hmem
            rcases hmem with h | h
            · subst candidate
              omega
            · have hvalue := hcHead value h
              omega
          have hspec :
              (∀ x ∈ candidate :: candidates, x ∈ value :: coveredTail) ↔
                (∀ x ∈ candidate :: candidates, x ∈ coveredTail) := by
            constructor
            · intro hall x hx
              have hmem := hall x hx
              simp only [List.mem_cons] at hmem
              rcases hmem with hEq | hmem
              · subst x
                exact False.elim (hnone hx)
              · exact hmem
            · intro hall x hx
              exact List.mem_cons_of_mem _ (hall x hx)
          have hrec := ih (candidate :: candidates) hc hn hvTail
          have hbeq : (candidate == value) = false := by simp [heq]
          rw [List.isSublist]
          simp only [hbeq]
          exact hrec.trans hspec.symm

def isExhaustive (hasElse : Bool) (candidates covered : List Nat) : Bool :=
  hasElse || candidates.isSublist covered

def coverageSpec (hasElse : Bool) (candidates covered : List Nat) : Bool :=
  hasElse || decide (∀ candidate ∈ candidates, candidate ∈ covered)

theorem allReachableCandidatesCovered (candidates covered : List Nat)
    (hc : List.Pairwise (· ≤ ·) candidates) (hn : candidates.Nodup)
    (hv : List.Pairwise (· ≤ ·) covered) :
    isExhaustive false candidates covered = true ↔
      ∀ candidate ∈ candidates, candidate ∈ covered := by
  simpa [isExhaustive] using isSublistCoverageSpec candidates covered hc hn hv

theorem duplicateCandidatesDoNotChangeCoverage (candidates covered : List Nat) :
    coverageSpec false (candidates ++ candidates) covered =
      coverageSpec false candidates covered := by
  simp [coverageSpec, List.mem_append]

theorem duplicateBranchesDoNotChangeCoverage (hasElse : Bool) (candidates branches : List Nat) :
    coverageSpec hasElse candidates (branches ++ branches) =
      coverageSpec hasElse candidates branches := by
  cases hasElse <;> simp [coverageSpec, List.mem_append]

theorem elseIsExhaustive (candidates covered : List Nat) :
    isExhaustive true candidates covered = true := by
  simp [isExhaustive]

theorem exhaustiveIffElseOrCovered (hasElse : Bool) (candidates covered : List Nat)
    (hc : List.Pairwise (· ≤ ·) candidates) (hn : candidates.Nodup)
    (hv : List.Pairwise (· ≤ ·) covered) :
    isExhaustive hasElse candidates covered = true ↔
      hasElse = true ∨ ∀ candidate ∈ candidates, candidate ∈ covered := by
  cases hasElse with
  | false => simpa [isExhaustive] using isSublistCoverageSpec candidates covered hc hn hv
  | true => simp [isExhaustive]

end WhenCoverage
