import ParserProofs.LambdaDestructuring

namespace ParserProofs.Tests.LambdaDestructuring

open ParserProofs.LambdaDestructuring

private def name : LDToken := ⟨.other, true⟩
private def comma : LDToken := ⟨.comma, false⟩
private def assign : LDToken := ⟨.assign, false⟩
private def valKw : LDToken := ⟨.valKw, false⟩
private def varKw : LDToken := ⟨.varKw, false⟩
private def lparen : LDToken := ⟨.lparen, false⟩
private def rparen : LDToken := ⟨.rparen, false⟩
private def colon : LDToken := ⟨.colon, false⟩
private def ty : LDToken := ⟨.other, true⟩

private def noOracles : LDOracles := {
  annotationEnd := fun _ _ => none
  typeWellFormed := fun _ _ _ => false
}

private def allTypes : LDOracles := {
  annotationEnd := fun _ _ => none
  typeWellFormed := fun _ _ _ => true
}

private def entries (tokens : List LDToken) (oracles : LDOracles := noOracles) : Bool :=
  ldIsEntries tokens oracles (2 * (tokens.length + 2))

-- Range splitting behavior.

example : ldEntryRanges [name, comma, name] = [(0, 1), (2, 3)] := by native_decide

-- A trailing comma yields no final empty entry.

example : ldEntryRanges [name, comma] = [(0, 1)] := by native_decide

example : ldEntryRanges [name, comma, name, comma] = [(0, 1), (2, 3)] := by native_decide

-- A comma nested inside brackets is not a split point.

example : ldEntryRanges [name, lparen, comma, rparen, comma, name] = [(0, 4), (5, 6)] := by native_decide

-- Entry validity: bare names are valid entries.

example : entries [name] = true := by native_decide

example : entries [name, comma, name] = true := by native_decide

-- val/var full forms are valid when consistent.

example : entries [valKw, name, comma, varKw, name] = true := by native_decide

-- Mixing full form and bare form is invalid.

example : entries [valKw, name, comma, name] = false := by native_decide

example : entries [name, comma, varKw, name] = false := by native_decide

-- Empty entries (leading comma, doubled comma) are invalid.

example : entries [comma, name] = false := by native_decide

example : entries [name, comma, comma, name] = false := by native_decide

-- A lone trailing comma after a valid entry stays valid (matches the Swift scanner,
-- which never validates a final empty segment).

example : entries [name, comma] = true := by native_decide

example : entries [valKw, name, comma] = true := by native_decide

-- `=` at top level requires the full form and exactly one property after it.

example : entries [valKw, name, assign, name] = true := by native_decide

example : entries [name, assign, name] = false := by native_decide

example : entries [valKw, name, assign, name, name] = false := by native_decide

example : entries [valKw, name, assign] = false := by native_decide


-- Type segments use the oracle lazily: without oracle approval the typed entry
-- is invalid, with approval it is valid.

example : entries [name, colon, ty] noOracles = false := by native_decide

example : entries [name, colon, ty] allTypes = true := by native_decide

-- Parse results: names, mutability, properties.

example : ldParseEntries [name, comma, varKw, name] =
    [⟨0, false, false, none⟩, ⟨3, true, true, none⟩] := by native_decide

example : ldParseEntries [valKw, name, assign, name] =
    [⟨1, true, false, some 3⟩] := by native_decide

example : ldMutableFlags (ldParseEntries [name, comma, name]) = [] := by native_decide

example : ldMutableFlags (ldParseEntries [varKw, name, comma, valKw, name]) = [true, false] := by
  native_decide

-- Range sanity, verified exhaustively for every token sequence up to length 4
-- over the structural alphabet: ranges stay in bounds, ordered, non-overlapping.

private def alphabet : List LDToken :=
  [name, comma, assign, valKw, varKw, lparen, rparen]

private def sequences : Nat → List (List LDToken)
  | 0 => [[]]
  | n + 1 => (sequences n).flatMap fun rest => alphabet.map fun tok => tok :: rest

private def rangesSane (tokens : List LDToken) : Bool :=
  let ranges := ldEntryRanges tokens
  ranges.all (fun range => range.1 ≤ range.2 && range.2 ≤ tokens.length) &&
    (ranges.zip ranges.tail).all (fun pair => pair.1.2 ≤ pair.2.1)

theorem rangesSaneExhaustiveSmall :
    [1, 2, 3, 4].all (fun n => (sequences n).all rangesSane) = true := by native_decide

end ParserProofs.Tests.LambdaDestructuring
