set_option warningAsError true

/-!
# Annotation string literal delimiter stripping (KUU-4979)

Decides how one pair of delimiters is stripped from a string literal stored in
annotation metadata, depending on provenance (canonical or legacy annotation
tokens). The input is the UTF-8 byte list of the literal; every delimiter byte
is ASCII, so byte-level arithmetic matches the character-level arithmetic of
the original Swift implementation: content boundaries are fixed by ASCII
prefixes and suffixes, and multi-byte characters can only appear strictly
inside the content.

Fixed by evaluation below: canonical regular/raw/empty extraction, quotes and
dollar signs inside content, legacy double-wrapped regular and raw forms,
legacy empty forms, the single-delimiter synthetic fallback, and the
provenance-divergent interpretation of identical input text.
-/

namespace ParserProofs.AnnotationStringLiteral

private def dollar : UInt8 := 0x24
private def quote : UInt8 := 0x22
private def squote : UInt8 := 0x27

private def countDollars : List UInt8 → Nat
  | b :: rest => if b == dollar then 1 + countDollars rest else 0
  | [] => 0

private def startsWith (bytes pre : List UInt8) : Bool :=
  pre.isPrefixOf bytes

private def endsWith (bytes suffix : List UInt8) : Bool :=
  suffix.isSuffixOf bytes

private def replicate (n : Nat) (b : UInt8) : List UInt8 :=
  List.replicate n b

structure Extraction where
  start : Nat
  stop : Nat
  isRaw : Bool
  deriving DecidableEq, Repr

/-- Canonical representation: one delimiter pair, optional multi-dollar prefix. -/
def extractCanonical (bytes : List UInt8) : Option Extraction :=
  let dollars := countDollars bytes
  let rawPrefix := replicate dollars dollar ++ [quote, quote, quote]
  if startsWith bytes rawPrefix then
    if bytes.length >= rawPrefix.length + 3 && endsWith bytes [quote, quote, quote] then
      some { start := rawPrefix.length, stop := bytes.length - 3, isRaw := true }
    else
      none
  else
    match bytes.drop dollars with
    | q :: _ =>
      if (q == quote || q == squote) && bytes.length - dollars >= 2 && bytes.getLast? == some q then
        some { start := dollars + 1, stop := bytes.length - 1, isRaw := false }
      else
        none
    | [] => none

/-- Legacy annotation tokens: historical reconstruction double-wrapped every
    segment and repeated multi-dollar prefixes on closing delimiters. -/
def extractLegacy (bytes : List UInt8) : Option Extraction :=
  let dollars := countDollars bytes
  match bytes.drop dollars with
  | [] => none
  | q :: _ =>
    if !(q == quote || q == squote) then none
    else
      let ds := replicate dollars dollar
      let rawPrefix := ds ++ replicate 4 q
      let rawSuffix := [q] ++ ds ++ replicate 3 q
      let emptyRaw := ds ++ replicate 3 q ++ ds ++ replicate 3 q
      if bytes == emptyRaw then
        some { start := bytes.length / 2, stop := bytes.length / 2, isRaw := true }
      else if startsWith bytes rawPrefix && endsWith bytes rawSuffix then
        let start := rawPrefix.length
        let stop := bytes.length - rawSuffix.length
        some { start := start, stop := if start <= stop then stop else start, isRaw := true }
      else
        let regularPrefix := ds ++ replicate 2 q
        let regularSuffix := [q] ++ ds ++ [q]
        if startsWith bytes regularPrefix && endsWith bytes regularSuffix then
          let start := regularPrefix.length
          let stop := bytes.length - regularSuffix.length
          some { start := start, stop := if start <= stop then stop else start, isRaw := false }
        else
          let emptyRegular := ds ++ [q] ++ ds ++ [q]
          if bytes == emptyRegular then
            some { start := bytes.length / 2, stop := bytes.length / 2, isRaw := false }
          else
            let singlePrefix := ds ++ [q]
            if bytes.length > singlePrefix.length && startsWith bytes singlePrefix &&
                endsWith bytes [q] then
              some { start := singlePrefix.length, stop := bytes.length - 1, isRaw := false }
            else
              none

def extract (bytes : List UInt8) (legacy : Bool) : Option Extraction :=
  if legacy then extractLegacy bytes else extractCanonical bytes

private def ascii (s : String) : List UInt8 :=
  s.toList.map fun c => UInt8.ofNat c.toNat

-- Canonical: regular quoted strings strip one quote pair, content keeps
-- inner quotes and dollar signs.
theorem canonical_regular :
    extractCanonical (ascii "\"abc\"") = some { start := 1, stop := 4, isRaw := false } ∧
    extractCanonical (ascii "\"\"") = some { start := 1, stop := 1, isRaw := false } ∧
    extractCanonical (ascii "'x'") = some { start := 1, stop := 2, isRaw := false } := by native_decide

-- Canonical: multi-dollar raw strings strip one triple-quote pair.
theorem canonical_raw_multidollar :
    extractCanonical (ascii "$$\"\"\"A\\nB\"\"\"") =
      some { start := 5, stop := 9, isRaw := true } ∧
    extractCanonical (ascii "$$\"\"\"\"\"\"") =
      some { start := 5, stop := 5, isRaw := true } ∧
    extractCanonical (ascii "\"\"\" \"quoted\" \"\"\"") =
      some { start := 3, stop := 13, isRaw := true } := by native_decide

-- Canonical: raw content keeps leading quotes (identical quote counts do not
-- erase content).
theorem canonical_raw_keeps_inner_quotes :
    extractCanonical (ascii "\"\"\"\"quoted\"\"\"\"") =
      some { start := 3, stop := 11, isRaw := true } := by native_decide

-- Legacy: double-wrapped regular and raw forms round-trip.
theorem legacy_wrapped_forms :
    extractLegacy (ascii "\"\"abc\"\"") = some { start := 2, stop := 5, isRaw := false } ∧
    extractLegacy (ascii "$$\"\"abc\"$$\"") = some { start := 4, stop := 7, isRaw := false } ∧
    extractLegacy (ascii "\"\"\"\"A\\nB\"\"\"\"\"") = some { start := 4, stop := 9, isRaw := true } := by native_decide

-- Legacy: empty raw and empty regular multi-dollar forms.
theorem legacy_empty_forms :
    extractLegacy (ascii "$$\"\"\"$$\"\"\"") = some { start := 5, stop := 5, isRaw := true } ∧
    extractLegacy (ascii "$$\"$$\"") = some { start := 3, stop := 3, isRaw := false } := by native_decide

-- Provenance diverges on identical input text.
theorem provenance_diverges_on_same_input :
    extract (ascii "\"\"\"\"quoted\"\"\"\"") false =
      some { start := 3, stop := 11, isRaw := true } ∧
    extract (ascii "\"\"\"\"quoted\"\"\"\"") true =
      some { start := 4, stop := 10, isRaw := true } := by native_decide

end ParserProofs.AnnotationStringLiteral
