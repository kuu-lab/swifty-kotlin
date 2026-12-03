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
      taScanAux rest (pos + 1) (TADepth.track { d with angle := d.angle + 1 } c)
    else if !inGroup && c == 2 then
      let angle' := d.angle - 1
      if angle' == 0 then pos + 1
      else taScanAux rest (pos + 1) (TADepth.track { d with angle := angle' } c)
    else
      taScanAux rest (pos + 1) (TADepth.track d c)

/-- Entry point: scan classified tokens starting just after the opening `<`.
    `pos` is the absolute index of the first token in the list. Returns the
    absolute index just past the closing `>`, or 0 when incomplete. -/
def taScan (tokens : List Nat) (pos : Nat) : Nat :=
  taScanAux tokens pos { angle := 1, paren := 0, bracket := 0, brace := 0, template := 0 }

end ParserProofs
