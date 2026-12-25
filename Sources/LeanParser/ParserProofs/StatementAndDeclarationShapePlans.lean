section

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
  simp
  rfl

end ParserProofs

end

section

/-!
# General statement range scan (KUU-4789)

Models `splitTokensIntoStatements` in `BuildASTPhase+BodyParsing.swift`:
split a token stream into statement ranges at top-level semicolons and
newlines (unless the newline is a continuation boundary). Nested and
template content never splits; range order is preserved. Semicolons are
consumed as separators and never appear inside a range.

Token word encoding: `class + 256 * hasLeadingNewline + 512 * continuation`
(same encoding as the lambda-body scan in KUU-4761).
- class 0: other    1: `;`
- 4: `(`   5: `)`   6: `[`    7: `]`       8: `{`    9: `}`
- 10: templateExprStart   11: templateExprEnd
-/

namespace ParserProofs

structure SRState where
  groupStart : Nat
  /-- whether the current group has any tokens -/
  isOpen : Bool
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  acc : List (Nat × Nat)
  deriving Repr

def SRState.isTop (st : SRState) : Bool :=
  st.paren == 0 && st.bracket == 0 && st.brace == 0 && st.template == 0

def srTrack (st : SRState) (cls : Nat) : SRState :=
  match cls with
  | 4 => { st with paren := st.paren + 1 }
  | 5 => { st with paren := st.paren - 1 }
  | 6 => { st with bracket := st.bracket + 1 }
  | 7 => { st with bracket := st.bracket - 1 }
  | 8 => { st with brace := st.brace + 1 }
  | 9 => { st with brace := st.brace - 1 }
  | 10 => { st with template := st.template + 1 }
  | 11 => { st with template := st.template - 1 }
  | _ => st

/-- One scan step at 0-based index `idx`. -/
def srStep (st : SRState) (idx word : Nat) : SRState :=
  let cls := word % 256
  let hasNewline := (word / 256) % 2 == 1
  let continuation := (word / 512) % 2 == 1
  if st.isTop && cls == 1 then
    -- Semicolon separator: flush the open group; never included in a range.
    let flushed :=
      if st.isOpen then (st.groupStart, idx) :: st.acc else st.acc
    { st with groupStart := idx + 1, isOpen := false, acc := flushed }
  else
    -- Newline split: flush before this token when not a continuation.
    let st1 :=
      if st.isTop && hasNewline && st.isOpen && !continuation then
        { st with groupStart := idx, isOpen := false, acc := (st.groupStart, idx) :: st.acc }
      else st
    -- Every non-semicolon token joins the current group.
    { srTrack st1 cls with isOpen := true }

def srScanAux : List Nat → Nat → SRState → SRState
  | [], _, st => st
  | w :: rest, idx, st => srScanAux rest (idx + 1) (srStep st idx w)

/-- Entry point: scan encoded tokens, returning statement ranges in order as
    (start, endExclusive) pairs, both 0-based. -/
def srScan (tokens : List Nat) : List (Nat × Nat) :=
  let st := srScanAux tokens 0
    { groupStart := 0, isOpen := false, paren := 0, bracket := 0, brace := 0,
      template := 0, acc := [] }
  let final :=
    if st.isOpen then (st.groupStart, tokens.length) :: st.acc else st.acc
  final.reverse

end ParserProofs

end

section

/- Original module: DeclarationValidationPlans. -/
section

namespace ParserProofs.ObjectOwnerPosition

inductive OwnerKind where
  | file | function | classDecl | enumDecl | interfaceDecl
  | objectDecl | companionObject | enumEntry | annotationClass
  deriving DecidableEq

def isLocalSite (owner : OwnerKind) (isLocalOwner : Bool) : Bool :=
  match owner with
  | .file => false
  | .function | .enumEntry => true
  | _ => isLocalOwner

def allowsCompanion (owner : OwnerKind) (isLocalOwner : Bool) : Bool :=
  match owner with
  | .classDecl | .enumDecl | .interfaceDecl | .annotationClass => !isLocalOwner
  | _ => false

def rejectsObject (owner : OwnerKind) (isLocalOwner isCompanion : Bool) : Bool :=
  if isCompanion then !allowsCompanion owner isLocalOwner else isLocalSite owner isLocalOwner

theorem enum_entry_rejects_either_object (isLocalOwner isCompanion : Bool) :
    rejectsObject .enumEntry isLocalOwner isCompanion = true := by
  cases isCompanion <;> rfl

theorem function_rejects_either_object (isLocalOwner isCompanion : Bool) :
    rejectsObject .function isLocalOwner isCompanion = true := by
  cases isCompanion <;> rfl

theorem file_accepts_only_named_objects (isLocalOwner isCompanion : Bool) :
    rejectsObject .file isLocalOwner isCompanion = isCompanion := by
  cases isCompanion <;> rfl

theorem local_nominal_rejects_either_object (owner : OwnerKind) (isCompanion : Bool)
    (notFile : owner ≠ .file) : rejectsObject owner true isCompanion = true := by
  cases owner <;> cases isCompanion <;> simp_all [rejectsObject, allowsCompanion, isLocalSite]

theorem nonlocal_annotation_accepts_either_object (isCompanion : Bool) :
    rejectsObject .annotationClass false isCompanion = false := by
  cases isCompanion <;> rfl

end ParserProofs.ObjectOwnerPosition

end

section

namespace ParserProofs.DeclarationModifierConflicts

inductive Modifier where
  | abstract | final | openModifier | privateModifier | overrideModifier
  | expect | actual | sealed | data | inner | value | inlineModifier
  deriving BEq, DecidableEq

inductive Kind where
  | member | classDecl

abbrev Pair := Modifier × Modifier

def conflictPairs : Kind → List Pair
  | .member =>
    [(.abstract, .final), (.final, .openModifier), (.privateModifier, .openModifier),
      (.privateModifier, .abstract), (.privateModifier, .overrideModifier), (.expect, .actual)]
  | .classDecl =>
    [(.abstract, .final), (.sealed, .final), (.final, .openModifier), (.data, .inner),
      (.data, .openModifier), (.data, .abstract), (.data, .sealed), (.data, .value),
      (.inlineModifier, .data), (.sealed, .openModifier), (.sealed, .inner)]

def partnerInPair (modifier : Modifier) (pair : Pair) : Option Modifier :=
  if modifier == pair.1 then some pair.2
  else if modifier == pair.2 then some pair.1
  else none

def firstPartner (modifier : Modifier) (pairs : List Pair) : Option Modifier :=
  pairs.findSome? (partnerInPair modifier)

def eligible (invalid : Modifier → Bool) (active : List Pair) (modifier : Modifier) : Bool :=
  !invalid modifier || active.any (fun pair => pair.2 == modifier)

def emissions (kind : Kind) (present invalid : Modifier → Bool) : List Pair :=
  let active := (conflictPairs kind).filter (fun pair => present pair.1 && present pair.2)
  let ordered := (active.flatMap (fun (first, second) => [first, second])).eraseDups
  (ordered.filter (eligible invalid active)).filterMap fun modifier =>
    (firstPartner modifier active).map (modifier, ·)

theorem first_partner (modifier : Modifier) (before after : List Pair) (pair : Pair)
    (noEarlierMatch : before.all (fun earlier => (partnerInPair modifier earlier).isNone) = true) :
    firstPartner modifier (before ++ pair :: after) =
      (partnerInPair modifier pair).orElse (fun _ => firstPartner modifier after) := by
  induction before with
  | nil =>
    cases h : partnerInPair modifier pair <;> simp [firstPartner, h, Option.orElse]
  | cons earlier rest ih =>
    simp only [List.all_cons, Bool.and_eq_true] at noEarlierMatch
    have h : partnerInPair modifier earlier = none := by
      cases he : partnerInPair modifier earlier <;> simp_all
    simpa [firstPartner, List.findSome?, h] using ih noEarlierMatch.2

theorem invalid_requires_second_position (invalid : Modifier → Bool) (active : List Pair)
    (modifier : Modifier) (h : invalid modifier = true) :
    eligible invalid active modifier = active.any (fun pair => pair.2 == modifier) := by
  simp [eligible, h]

end ParserProofs.DeclarationModifierConflicts

end

end
