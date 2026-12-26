import Init.Omega

section

/-! Token-boundary and nullable-suffix decisions for Kotlin type references. -/

/-!
# Named type segment boundary scan (KUU-4794)

Models the boundary decisions of `parseNamedTypeOnly` in
`TypeRefParserCore.swift`: the first name segment, optional type arguments
belonging to the immediately preceding segment, the `.`-separated qualified
path loop, and the nullable `?` suffix.

Type-argument parsing itself is recursive host logic and stays in Swift;
its consumed width at each `<` position is supplied as an oracle paired with
each token class. `identifier(...)` acceptance also stays host-side and is
folded into the token classification (class 1 = name token).

Token classes:
- 0: other
- 1: name token (identifier accepted under the active options)
- 2: `.` (dot)
- 3: `<` (lessThan — the paired width is the type-args consumption including
  the `<` itself, or 0 when no valid type arguments start here)
- 4: `?` (question)

The scan succeeds iff position 0 is a name token. On success `consumed` is the
number of tokens the whole named type occupies, matching the original `next`.
-/

namespace ParserProofs

structure NTScanOutcome where
  success : Bool
  consumed : Nat
  nullable : Bool
  segments : Nat
  deriving Repr, DecidableEq

/-- Forward scan after the mandatory first name. `pos` counts consumed tokens. -/
private def ntScanTail : Nat → List (Nat × Nat) → Nat → Nat → NTScanOutcome
  | 0, _, pos, segs => ⟨false, pos, false, segs⟩
  | _ + 1, (4, _) :: _, pos, segs => ⟨true, pos + 1, true, segs⟩
  | fuel + 1, (3, width + 1) :: rest, pos, segs =>
      ntScanTail fuel (rest.drop width) (pos + 1 + width) segs
  | fuel + 1, (2, _) :: (1, _) :: rest, pos, segs =>
      ntScanTail fuel rest (pos + 2) (segs + 1)
  | _ + 1, _, pos, segs => ⟨true, pos, false, segs⟩

/-- Entry point: scan `tokens` (class, typeArgsWidth pairs) from position 0. -/
def ntScan : List (Nat × Nat) → NTScanOutcome
  | (1, _) :: rest => ntScanTail (rest.length + 1) rest 1 1
  | _ => ⟨false, 0, false, 0⟩

end ParserProofs

section
set_option warningAsError true

namespace ParserProofs.NullableTypeRef

inductive LeafKind where
  | missing
  | nullableType
  | intersection
  deriving DecidableEq

inductive LeafAction where
  | reject
  | reuseRoot
  | reuseLeaf
  | replaceLeaf
  deriving DecidableEq

structure Modifiers where
  grouped : Bool
  nullable : Bool
  isSuspend : Bool
  hasContextReceivers : Bool

def leafAction (modifiers : Modifiers) (kind : LeafKind) (annotationDepth : Nat)
    (innerNullable : Bool) : LeafAction :=
  if modifiers.grouped && !modifiers.nullable && !modifiers.isSuspend &&
      !modifiers.hasContextReceivers then
    if kind == .missing && annotationDepth == 0 then .reject else .reuseRoot
  else match kind with
    | .missing => if modifiers.grouped then .reject else .reuseLeaf
    | .intersection =>
      if modifiers.grouped && modifiers.nullable then .reject else .reuseLeaf
    | .nullableType =>
      if !modifiers.grouped && innerNullable then .reuseLeaf else .replaceLeaf

def annotationOrder (action : LeafAction) (depth : Nat) : List Nat :=
  match action with
  | .reject | .reuseRoot => []
  | .reuseLeaf | .replaceLeaf => (List.range depth).reverse

theorem nullable_variant_reuses_leaf (depth : Nat) :
    leafAction ⟨false, true, false, false⟩ .nullableType depth true = .reuseLeaf ∧
    leafAction ⟨false, true, false, false⟩ .intersection depth false = .reuseLeaf ∧
    leafAction ⟨false, true, false, false⟩ .missing depth false = .reuseLeaf := by
  simp [leafAction]

theorem nullable_group_decisions (depth : Nat) (innerNullable : Bool) :
    leafAction ⟨true, true, false, false⟩ .nullableType depth innerNullable = .replaceLeaf ∧
    leafAction ⟨true, true, false, false⟩ .intersection depth innerNullable = .reject ∧
    leafAction ⟨true, false, false, false⟩ .nullableType depth innerNullable = .reuseRoot := by
  simp [leafAction]

theorem rewraps_innermost_first (depth : Nat) :
    annotationOrder .reuseLeaf (depth + 1) = depth :: annotationOrder .reuseLeaf depth ∧
    annotationOrder .replaceLeaf (depth + 1) = depth :: annotationOrder .replaceLeaf depth := by
  simp [annotationOrder, List.range_succ]

end ParserProofs.NullableTypeRef
end

end

section

namespace ParserProofs.AnnotatedFunctionType

inductive ContextArgument where
  | absent
  | missing
  | invalid
  | count (value : Nat)
  deriving DecidableEq, Repr

inductive Classifier where
  | other
  | functionType
  | negativeArity
  | functionN (arity : Nat)
  deriving DecidableEq, Repr

structure Layout where
  contextEnd : Nat
  receiverIndex : Option Nat
  parameterStart : Nat
  returnIndex : Nat
  deriving DecidableEq, Repr

inductive Decision where
  | unchanged
  | normalize (layout : Layout)
  | missingContextCount
  | invalidContextCount
  | requiresFunctionN (hasContext : Bool)
  | contextCountExceedsArity
  | wrongArgumentCount (hasContext : Bool)
  | missingReceiver
  | extensionOnFunctionZero
  deriving DecidableEq, Repr

def functionNDecision (hasExtension hasContext : Bool)
    (contextCount arity argumentCount : Nat) : Decision :=
  if arity < contextCount then
    .contextCountExceedsArity
  else if argumentCount ≠ arity + 1 then
    .wrongArgumentCount hasContext
  else if hasExtension && contextCount == arity then
    if hasContext then .missingReceiver else .extensionOnFunctionZero
  else
    .normalize ⟨contextCount, if hasExtension then some contextCount else none,
      contextCount + (if hasExtension then 1 else 0), arity⟩

def decide (hasExtension : Bool) (context : ContextArgument)
    (classifier : Classifier) (argumentCount : Nat) : Decision :=
  let withContext (hasContext : Bool) (count : Nat) :=
    match classifier with
    | .other => .requiresFunctionN hasContext
    | .functionType => .unchanged
    | .negativeArity => .contextCountExceedsArity
    | .functionN arity => functionNDecision hasExtension hasContext count arity argumentCount
  match context with
  | .absent => if hasExtension then withContext false 0 else .unchanged
  | .missing => .missingContextCount
  | .invalid => .invalidContextCount
  | .count count => withContext true count

theorem normalizedLayoutPartitionsArguments {hasExtension hasContext : Bool}
    {contextCount arity argumentCount : Nat} {layout : Layout}
    (h : functionNDecision hasExtension hasContext contextCount arity argumentCount =
      .normalize layout) :
    layout.contextEnd ≤ layout.parameterStart ∧
    layout.parameterStart ≤ layout.returnIndex ∧
    layout.returnIndex + 1 = argumentCount ∧
    (match layout.receiverIndex with
      | none => layout.parameterStart = layout.contextEnd
      | some index => index = layout.contextEnd ∧ layout.parameterStart = index + 1) := by
  unfold functionNDecision at h
  split at h
  · contradiction
  split at h
  · contradiction
  split at h
  · split at h <;> contradiction
  · cases h
    cases hasExtension <;> simp_all <;> omega

end ParserProofs.AnnotatedFunctionType

end

section

/-!
# Annotation type-arguments end scan (KUU-4791)

Models `endOfTypeArguments` in `AnnotationParsingSupport.swift`: starting at
a `<`, find the index just past the matching top-level `>`. Angle brackets
inside expression groups — parentheses, brackets, braces, or string template
expressions — do not count toward the angle depth, so type arguments whose
contents contain comparisons or nested generics inside lambdas/templates are
still bounded correctly. Incomplete input (EOF before the depth reaches zero)
yields no end position.

Token classes:
- 0: other
- 1: `<`   2: `>`   3: `(`   4: `)`   5: `[`   6: `]`
- 7: `{`   8: `}`   9: templateExprStart   10: templateExprEnd
-/

namespace ParserProofs

structure TADepth where
  angle : Nat
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  deriving Repr, DecidableEq

def TADepth.inExpressionGroup (d : TADepth) : Bool :=
  d.paren > 0 || d.bracket > 0 || d.brace > 0 || d.template > 0

/-- Depth update applied to every token after the angle check, mirroring the
    host's track ordering. -/
def TADepth.track (d : TADepth) (c : Nat) : TADepth :=
  match c with
  | 3 => { d with paren := d.paren + 1 }
  | 4 => { d with paren := d.paren - 1 }
  | 5 => { d with bracket := d.bracket + 1 }
  | 6 => { d with bracket := d.bracket - 1 }
  | 7 => { d with brace := d.brace + 1 }
  | 8 => { d with brace := d.brace - 1 }
  | 9 => { d with template := d.template + 1 }
  | 10 => { d with template := d.template - 1 }
  | _ => d

/-- Forward scan. `pos` is the absolute index of the head token.
    Returns the 1-based end position (index just past the closing `>`),
    or 0 when the input ends first. -/
def taScanAux : List Nat → Nat → TADepth → Nat
  | [], _, _ => 0
  | c :: rest, pos, d =>
    let inGroup := d.inExpressionGroup
    if !inGroup && c == 1 then
      taScanAux rest (pos + 1) { d with angle := d.angle + 1 }
    else if !inGroup && c == 2 then
      let angle' := d.angle - 1
      if angle' == 0 then pos + 1
      else taScanAux rest (pos + 1) { d with angle := angle' }
    else
      taScanAux rest (pos + 1) (TADepth.track d c)

/-- Entry point: scan classified tokens starting just after the opening `<`.
    `pos` is the absolute index of the first token in the list. Returns the
    absolute index just past the closing `>`, or 0 when incomplete. -/
def taScan (tokens : List Nat) (pos : Nat) : Nat :=
  taScanAux tokens pos { angle := 1, paren := 0, bracket := 0, brace := 0, template := 0 }

end ParserProofs

end
