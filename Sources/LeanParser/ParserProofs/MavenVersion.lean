namespace ParserProofs.MavenVersion

/-- Swift tokenizes the spelling and supplies numeric values or lowercase NFC UTF-8. -/
inductive Part where
  | number (value : Nat)
  | word (key : List UInt8)
  deriving DecidableEq

def qualifierRanks : List (List UInt8 × Nat) :=
  ([("dev", 0), ("rc", 2), ("snapshot", 3), ("final", 4), ("ga", 5),
    ("release", 6), ("sp", 7)] : List (String × Nat)).map
      fun (word, rank) => (word.toUTF8.data.toList, rank)

def qualifierRank (key : List UInt8) : Nat :=
  (qualifierRanks.lookup key).getD 1

def comparePart : Part → Part → Ordering
  | .number left, .number right => compare left right
  | .word left, .word right =>
    (compare (qualifierRank left) (qualifierRank right)).then (compare left right)
  | .word _, .number _ => .lt
  | .number _, .word _ => .gt

def compareExtra : Part → Ordering
  | .number _ => .gt
  | .word _ => .lt

def compareVersion : List Part → List Part → Ordering
  | [], [] => .eq
  | [], right :: _ => (compareExtra right).swap
  | left :: _, [] => compareExtra left
  | left :: leftRest, right :: rightRest =>
    match comparePart left right with
    | .eq => compareVersion leftRest rightRest
    | order => order

end ParserProofs.MavenVersion
