/-
KUU-5010: serialization plugin property selection and SerialName shaping.

Input model: each child declaration of the class carries
- eligibility bits (property kind, non-synthetic, non-static, non-Transient)
- its fallback property name (interned id)
- the first arguments of its `@SerialName` annotations, in order, as byte
  lists (host guarantees ASCII; non-ASCII input is rejected upstream and the
  host falls back).

The scan selects eligible children preserving declaration order, picks the
first shaping-successful annotation argument, and applies the shaping rule:
trim ASCII whitespace, remove every `value=` occurrence, trim again, then
unquote when wrapped in `"`, else use the trimmed text when non-empty.
Shaping failure (empty result) falls back to the property name.
-/

namespace ParserProofs

structure SPChild where
  eligible : Bool
  nameId : Nat
  snArgs : List (List Nat)
  deriving Repr, DecidableEq

def spIsWS (b : Nat) : Bool := b == 32 || b == 9 || b == 10 || b == 13

def spTrim (bytes : List Nat) : List Nat :=
  let rec dropWhileWS : List Nat → List Nat
    | [] => []
    | x :: xs => if spIsWS x then dropWhileWS xs else x :: xs
  dropWhileWS (dropWhileWS bytes.reverse).reverse

/-- Remove every occurrence of `value=` (the bytes of "value=").
    Fuel-bounded; the recursion consumes at least one byte per step, so
    `bytes.length + 1` always suffices. -/
def spStripValueEqF (fuel : Nat) (bytes : List Nat) : List Nat :=
  let needle := [118, 97, 108, 117, 101, 61] -- "value="
  match fuel with
  | 0 => []
  | n + 1 =>
    match bytes with
    | [] => []
    | x :: rest =>
      if needle.isPrefixOf bytes then spStripValueEqF n (bytes.drop 6)
      else x :: spStripValueEqF n rest

def spStripValueEq (bytes : List Nat) : List Nat := spStripValueEqF (bytes.length + 1) bytes

def spShape (bytes : List Nat) : Option (List Nat) :=
  let trimmed := spTrim (spStripValueEq (spTrim bytes))
  if trimmed.length >= 2 && trimmed.head? == some 34 && trimmed.getLast? == some 34 then
    some ((trimmed.drop 1).dropLast)
  else if trimmed.isEmpty then none
  else some trimmed

/-- Only the first annotation argument participates; an empty shaped
    result keeps the property name, matching the host fallback. -/
def spSelectName (nameId : Nat) (args : List (List Nat)) : List Nat ⊕ Nat :=
  match args.head? with
  | none => .inr nameId
  | some a =>
    match spShape a with
    | some shaped => .inl shaped
    | none => .inr nameId

structure SPSelection where
  nameId : Nat
  serialBytes : Option (List Nat)
  deriving Repr, DecidableEq

def spScan (children : List SPChild) : List SPSelection :=
  children.filterMap (fun c =>
    if !c.eligible then none
    else match spSelectName c.nameId c.snArgs with
      | .inl bytes => some ⟨c.nameId, some bytes⟩
      | .inr id => some ⟨id, none⟩)

end ParserProofs
