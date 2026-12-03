/-
KUU-4833: Lean port of `classifyStatementLeadingToken` +
`resolveStatementKind` — statement CST kind classification.

Leading token classes: 0 other, 1 `if`, 2 `when`, 3 `try`, 4 call candidate
(identifier / backtickedIdentifier / softKeyword).
Output kinds: 0 statement, 1 ifExpr, 2 whenExpr, 3 tryExpr, 4 callExpr.
Per-child input bits: bit 0 = child is a block node, bit 1 = child is an
`(` token.
-/
namespace ParserProofs

inductive SKKind where
  | statement | ifExpr | whenExpr | tryExpr | callExpr
deriving Repr, DecidableEq

def skEncode : SKKind → Nat
  | .statement => 0 | .ifExpr => 1 | .whenExpr => 2 | .tryExpr => 3 | .callExpr => 4

/-- Candidate from the leading token class. -/
def skCandidate : Nat → SKKind
  | 1 => .ifExpr
  | 2 => .whenExpr
  | 3 => .tryExpr
  | 4 => .callExpr
  | _ => .statement

/-- Whether any child is a block node or an `(` token. -/
def skHasParensOrBlock : List Nat → Bool
  | [] => false
  | b :: rest => (b % 2 == 1) || ((b / 2) % 2 == 1) || skHasParensOrBlock rest

/-- Resolution over the child bit list. -/
def skResolve (candidate : SKKind) (children : List Nat) : SKKind :=
  match candidate with
  | .ifExpr | .whenExpr | .tryExpr => candidate
  | .callExpr =>
    if skHasParensOrBlock children then .callExpr
    else .statement
  | .statement => .statement

/-- Full pipeline. -/
def skClassify (leadClass : Nat) (children : List Nat) : SKKind :=
  skResolve (skCandidate leadClass) children

/-- Explicit control-flow kinds are always preserved. -/
theorem sk_control_preserved (children : List Nat) :
    skClassify 1 children = .ifExpr ∧
    skClassify 2 children = .whenExpr ∧
    skClassify 3 children = .tryExpr := by
  refine ⟨?_, ?_, ?_⟩ <;> rfl

theorem skHasParensOrBlock_false (children : List Nat)
    (h : ∀ bits ∈ children, bits % 2 = 0 ∧ (bits / 2) % 2 = 0) :
    skHasParensOrBlock children = false := by
  induction children with
  | nil => rfl
  | cons b rest ih =>
    have hb := h b List.mem_cons_self
    have hrest : ∀ bits ∈ rest, bits % 2 = 0 ∧ (bits / 2) % 2 = 0 :=
      fun bits hb2 => h bits (List.mem_cons_of_mem b hb2)
    have ih' := ih hrest
    simp [skHasParensOrBlock, hb.1, hb.2, ih']

/-- A call candidate without parens or a block collapses to statement. -/
theorem sk_call_candidate_no_parens (children : List Nat)
    (h : ∀ bits ∈ children, bits % 2 = 0 ∧ (bits / 2) % 2 = 0) :
    skClassify 4 children = .statement := by
  unfold skClassify skCandidate skResolve
  rw [skHasParensOrBlock_false children h]
  rfl

/-- A call candidate with an `(` or block child stays callExpr. -/
theorem sk_call_candidate_with_parens :
    skClassify 4 [2] = .callExpr ∧ skClassify 4 [1] = .callExpr := by
  refine ⟨?_, ?_⟩ <;> rfl

/-- Non-call candidates never become callExpr. -/
theorem sk_other_never_call (leadClass : Nat) (children : List Nat)
    (h : leadClass ≠ 4) (h1 : leadClass ≠ 1) (h2 : leadClass ≠ 2) (h3 : leadClass ≠ 3) :
    skClassify leadClass children = .statement := by
  unfold skClassify skCandidate
  simp [h, h1, h2, h3]
  rfl

end ParserProofs
