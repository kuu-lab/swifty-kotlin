/-!
# LSP edit range selection (KUU-4944)

Models `declarationModifierInsertionRange` and `constModifierRemovalRange`
in `LSPServer/Features/CodeActionFeature.swift`.

- **override insertion**: the first token that belongs to the diagnostic's
  file, lies inside the diagnostic range, and is `fun`/`val`/`var` — the
  insertion point is its start.
- **const removal**: the first `const` token in the file inside the
  diagnostic range, but only when the *next* token (in file order, no range
  requirement) is a `var` in the same file. When the gap between them is
  horizontal whitespace only, the removal extends to the `var`'s start;
  otherwise it ends at the `const`'s end.

File membership, diagnostic containment, and gap whitespace-ness are
host-computed per token (the gap oracle at index `i` describes the text
between token `i`'s end and token `i+1`'s start).

Token classes: 0 other, 1 fun, 2 val, 3 var, 4 const.
-/

namespace ParserProofs

structure LSPEditToken where
  cls : Nat
  fileMatch : Nat
  inRange : Nat
  gapWS : Nat
  startPos : Nat
  endPos : Nat
  deriving Repr

/-- First in-file, in-range fun/val/var start position, if any. -/
def overrideInsertion : List LSPEditToken → Option Nat
  | [] => none
  | t :: rest =>
    if t.fileMatch == 1 && t.inRange == 1 && (t.cls == 1 || t.cls == 2 || t.cls == 3) then
      some t.startPos
    else overrideInsertion rest

/-- First in-file, in-range `const` whose next token is an in-file `var`. -/
def constRemoval : List LSPEditToken → Option (Nat × Nat)
  | [] => none
  | [_] => none
  | t :: nxt :: rest =>
    if t.fileMatch == 1 && t.inRange == 1 && t.cls == 4 then
      if nxt.cls == 3 && nxt.fileMatch == 1 then
        let endPos := if t.gapWS == 1 then nxt.startPos else t.endPos
        some (t.startPos, endPos)
      else none
    else constRemoval (nxt :: rest)

end ParserProofs
