/-
  EnumHeaderScan.lean — Lean model of `parseEnumHeaderTail`'s token-stream scan
  (KotlinParser+Declarations.swift), shared with the flat header scan in
  KotlinParser+Statements.swift.

  The scan walks the token stream tracking bracket depth and the delegate
  expression brace tracker.  A top-level `{` that does NOT continue a delegate
  expression ends the header (the enum body starts there); a top-level `}`,
  a newline before a declaration-start token, or EOF end it without a body.

  Token encoding: bits 0-5 token class, bit 6 leadingNewline, bit 7 declarationStart.
  Classes:
    0 other, 1 lBrace, 2 rBrace, 3 lParen, 4 rParen, 5 lBracket, 6 rBracket,
    7 lessThan, 8 greaterThan, 9 comma, 10 templateExprStart, 11 templateExprEnd,
    12 bySoft, 13 objectKw, 14 whenKw, 15 ifKw, 16 elseKw, 17 tryKw, 18 finallyKw,
    19 doKw, 20 catchKw, 21 forKw, 22 whileKw
-/

namespace ParserProofs

structure EHState where
  angle : Nat
  paren : Nat
  bracket : Nat
  brace : Nat
  sawBy : Bool
  objectPendingBody : Bool
  previous : Nat          -- token class of previous token, 0 = none/other
  parenControl : List Bool  -- stack: paren follows control keyword
  closedParenControl : Bool
  deriving Repr, DecidableEq

private def ehClass (w : Nat) : Nat := w % 64
private def ehNewline (w : Nat) : Bool := (w / 64) % 2 == 1
private def ehDeclStart (w : Nat) : Bool := (w / 128) % 2 == 1

private def isControlKw (cls : Nat) : Bool :=
  cls == 14 || cls == 15 || cls == 20 || cls == 21 || cls == 22  -- when if catch for while

/-- braceContinuesDelegateExpression over the encoded state. -/
private def ehBraceContinuesDelegate (st : EHState) : Bool :=
  if !st.sawBy then false
  else if st.objectPendingBody then true
  else
    st.previous == 12 || st.previous == 14 || st.previous == 15 || st.previous == 16 ||
    st.previous == 17 || st.previous == 18 || st.previous == 19 || st.previous == 13 ||
    (st.previous == 4 && st.closedParenControl)

inductive EHOutcome where
  | bodyFound (index : Nat)      -- position of the top-level `{` that starts the body
  | noBody (index : Nat)         -- stop position (rBrace / newline-decl / EOF)
  deriving Repr, DecidableEq

/-- The scan. `ehScan st input index` — structurally recursive on input. -/
def ehScan (st : EHState) : List Nat → Nat → EHOutcome
  | [], index => .noBody index
  | w :: rest, index =>
    let cls := ehClass w
    let atTop := st.paren == 0 && st.bracket == 0 && st.brace == 0 && st.angle == 0
    if atTop && cls == 1 then
      if ehBraceContinuesDelegate st then
        -- consume the brace as a delegate-continuation token
        let st' := ehTrack (ehNote st cls atTop) cls
        ehScan st' rest (index + 1)
      else
        .bodyFound index
    else if atTop && cls == 2 then
      .noBody index
    else if atTop && ehNewline w && ehDeclStart w then
      .noBody index
    else
      let st' := ehTrack (ehNote st cls atTop) cls
      ehScan st' rest (index + 1)
where
  ehNote (st : EHState) (cls : Nat) (atTop : Bool) : EHState :=
    ehNoteImpl st cls atTop
  ehTrack (st : EHState) (cls : Nat) : EHState :=
    { st with
      angle := if cls == 7 then st.angle + 1 else if cls == 8 then st.angle - 1 else st.angle,
      paren := if cls == 3 then st.paren + 1 else if cls == 4 then st.paren - 1 else st.paren,
      bracket := if cls == 5 then st.bracket + 1 else if cls == 6 then st.bracket - 1 else st.bracket,
      brace := if cls == 1 then st.brace + 1 else if cls == 2 then st.brace - 1 else st.brace }
  ehNoteImpl (st : EHState) (cls : Nat) (atTop : Bool) : EHState :=
    let sawBy :=
      if atTop then
        if cls == 12 then true
        else if cls == 9 && !st.objectPendingBody then false
        else st.sawBy
      else st.sawBy
    let objectPending :=
      if atTop then
        if sawBy && cls == 13 then true
        else if st.objectPendingBody && cls == 1 then false
        else st.objectPendingBody
      else st.objectPendingBody
    let (parenControl, closedControl) :=
      if sawBy then
        if cls == 3 then (isControlKw st.previous :: st.parenControl, st.closedParenControl)
        else if cls == 4 then
          match st.parenControl with
          | [] => ([], false)
          | x :: rest => (rest, x)
        else (st.parenControl, st.closedParenControl)
      else (st.parenControl, st.closedParenControl)
    { st with sawBy, objectPendingBody := objectPending, previous := cls,
              parenControl, closedParenControl := closedControl }

def ehScanHeader (input : List Nat) : EHOutcome :=
  ehScan { angle := 0, paren := 0, bracket := 0, brace := 0,
           sawBy := false, objectPendingBody := false, previous := 0,
           parenControl := [], closedParenControl := false } input 0

end ParserProofs
