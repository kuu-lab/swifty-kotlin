import ParserProofs.ObjectAccessorScan

/-!
KUU-4786: object-literal member range merging.

Token words reuse `ObjectAccessorScan` classes and add:
15 `by`, 16 `;`, 17 `context`, 18 `@`, 19 `.`, 20 identifier-like,
21 reserved. Bit 512 marks declaration modifiers; bit 256 remains the host-encoded line-end
continuation fact used by the existing accessor scan.

Input ranges are the already split statement ranges. Lean decides which ranges
merge for accessor/block continuations and dangling multiline `context` clauses.
-/
namespace ParserProofs

def omClass (w : Nat) : Nat := w % 256
def omGet (w : Nat) : Bool := omClass w == 1
def omSet (w : Nat) : Bool := omClass w == 2
def omAssign (w : Nat) : Bool := omClass w == 7
def omLBrace (w : Nat) : Bool := omClass w == 8
def omBy (w : Nat) : Bool := omClass w == 15
def omSemicolon (w : Nat) : Bool := omClass w == 16
def omContext (w : Nat) : Bool := omClass w == 17
def omAt (w : Nat) : Bool := omClass w == 18
def omDot (w : Nat) : Bool := omClass w == 19
def omIdentifierLike (w : Nat) : Bool := omClass w == 20
def omModifier (w : Nat) : Bool := (w / 512) % 2 == 1
def omLParen (w : Nat) : Bool := omClass w == 5
def omRParen (w : Nat) : Bool := omClass w == 6

structure OMRange where
  startIndex : Nat
  endIndex : Nat
deriving Repr, DecidableEq

def omGroup (tokens : List Nat) (range : OMRange) : List Nat :=
  (tokens.drop range.startIndex).take (range.endIndex - range.startIndex)

def omRangeStartsWithAccessor (group : List Nat) : Bool :=
  match group with
  | w :: _ => omGet w || omSet w
  | [] => false

def omRangeStartsWithBlock (group : List Nat) : Bool :=
  match group with
  | w :: _ => omLBrace w
  | [] => false

/-- Find a top-level `by`; a top-level `=` first means the property has an
    initializer rather than a delegate. Depth is bracket/brace/paren only. -/
def omHasTopLevelDelegate : List Nat → OADepth → Bool
  | [], _ => false
  | w :: rest, depth =>
    if omAssign w && depth.isTop then false
    else if omBy w && depth.isTop then true
    else omHasTopLevelDelegate rest (depth.track (omClass w))

/-- Offset of the `)` matching the opening paren immediately before `rest`.
    The offset is relative to the first token after that opening paren. -/
def omParenCloseOffset : Nat → List Nat → Option Nat
  | _, [] => none
  | depth, w :: rest =>
    if omLParen w then
      (omParenCloseOffset (depth + 1) rest).map (· + 1)
    else if omRParen w then
      if depth == 1 then some 0 else (omParenCloseOffset (depth - 1) rest).map (· + 1)
    else
      (omParenCloseOffset depth rest).map (· + 1)

/-- Whether a member prefix ends just after an accessor parameter list or has
    a top-level delegate marker, so a following `{...}` range is its body. -/
def omNeedsBraceContinuation (group : List Nat) : Bool :=
  let combined := group.filter (fun w => !omSemicolon w)
  if combined.isEmpty then false
  else if omHasTopLevelDelegate combined ⟨0, 0, 0⟩ then true
  else
    let accessor := oaScan combined 1 true
    if accessor == 0 then false
    else
      let accessorIndex := accessor - 1
      let afterOpen := combined.drop (accessorIndex + 2)
      match omParenCloseOffset 1 afterOpen with
      | none => false
      | some offset => accessorIndex + 2 + offset == combined.length - 1

/-- Skip a parenthesized group whose opening token is the head of the input. -/
def omSkipParenGroup : List Nat → Nat → Option (List Nat)
  | [], _ => none
  | w :: rest, depth =>
    if omLParen w then omSkipParenGroup rest (depth + 1)
    else if omRParen w then
      if depth <= 1 then some rest else omSkipParenGroup rest (depth - 1)
    else if depth == 0 then some rest
    else omSkipParenGroup rest depth

/-- Skip the simple annotation shape used by the object-member context scan:
    `@` followed by identifier-like/dot path and an optional argument group. -/
def omSkipAnnotation : List Nat → Option (List Nat)
  | [] => none
  | _ :: rest =>
    let rec path : List Nat → List Nat
      | w :: tail =>
        if omIdentifierLike w || omDot w then path tail else w :: tail
      | [] => []
    let afterPath := path rest
    match afterPath with
    | w :: _tail =>
      if omLParen w then some ((omSkipParenGroup afterPath 0).getD []) else some afterPath
    | [] => some []

/-- Whether a range consists only of annotations/modifiers and at least one
    complete `context(...)` clause. -/
def omIsDanglingContextClause (group : List Nat) : Bool :=
  let rec go : List Nat → Bool → Nat → Bool
    | [], saw, _ => saw
    | _, _, 0 => false
    | w :: rest, saw, fuel + 1 =>
      if omAt w then
        match omSkipAnnotation (w :: rest) with
        | none => false
        | some tail => go tail saw fuel
      else if omContext w then
        match rest with
        | openParen :: afterOpen =>
          if !omLParen openParen then false
          else
            match omSkipParenGroup (openParen :: afterOpen) 0 with
            | none => false
            | some tail => go tail true fuel
        | [] => false
      else if omModifier w then go rest saw fuel
      else false
  go group false (group.length + 1)

def omMergeBraceStep (tokens : List Nat) (range : OMRange) (accRev : List OMRange) : List OMRange :=
  match accRev with
  | last :: tail =>
    let group := omGroup tokens range
    let lastGroup := omGroup tokens last
    if omRangeStartsWithAccessor group ||
       (omRangeStartsWithBlock group && omNeedsBraceContinuation lastGroup) then
      { last with endIndex := range.endIndex } :: tail
    else range :: last :: tail
  | [] => [range]

def omMergeBraceRanges (tokens : List Nat) : List OMRange → List OMRange
  | [] => []
  | range :: rest =>
    (rest.foldl (fun acc r => omMergeBraceStep tokens r acc) [range]).reverse

def omMergeContextStep (range : OMRange) (state : List OMRange × Option Nat) (isContext : Bool) :
    List OMRange × Option Nat :=
  let (accRev, pending) := state
  if isContext then
    (accRev, some (pending.getD range.startIndex))
  else
    ({ startIndex := pending.getD range.startIndex, endIndex := range.endIndex } :: accRev, none)

def omMergeContextRanges (tokens : List Nat) (ranges : List OMRange) : List OMRange :=
  let step := fun state range =>
    omMergeContextStep range state (omIsDanglingContextClause (omGroup tokens range))
  let (accRev, pending) := ranges.foldl step ([], none)
  let completed := accRev.reverse
  match pending, ranges.getLast? with
  | some start, some last => completed ++ [{ startIndex := start, endIndex := last.endIndex }]
  | _, _ => completed

def omObjectLiteralMemberRanges (tokens : List Nat) (baseRanges : List OMRange) : List OMRange :=
  let validRanges := baseRanges.filter (fun range => range.startIndex < range.endIndex)
  omMergeContextRanges tokens (omMergeBraceRanges tokens validRanges)

theorem om_empty_ranges : omObjectLiteralMemberRanges [] [] = [] := by
  native_decide

theorem om_block_continuation_merges_accessible_header :
    omObjectLiteralMemberRanges [20, 1, 5, 6, 8]
      [{ startIndex := 0, endIndex := 4 }, { startIndex := 4, endIndex := 5 }] =
      [{ startIndex := 0, endIndex := 5 }] := by
  native_decide

theorem om_context_clause_glues_to_following_member :
    omObjectLiteralMemberRanges [17, 5, 20, 6, 21, 20]
      [{ startIndex := 0, endIndex := 4 }, { startIndex := 4, endIndex := 6 }] =
      [{ startIndex := 0, endIndex := 6 }] := by
  native_decide

theorem om_independent_members_do_not_merge :
    omObjectLiteralMemberRanges [20, 20]
      [{ startIndex := 0, endIndex := 1 }, { startIndex := 1, endIndex := 2 }] =
      [{ startIndex := 0, endIndex := 1 }, { startIndex := 1, endIndex := 2 }] := by
  native_decide

end ParserProofs
