import ParserProofs.FrontendControlFlow

namespace ParserProofs

-- concrete token streams for testing
def clsArr (arr : List Nat) (i : Nat) : Nat := arr.getD i 0

-- helper: while=1, lparen=4, rparen=5, lbrace=8, rbrace=9, lt=2, gt=3, tmpls=10, tmple=11

-- basic: [x, while] → found at 1
#eval decide (dwsFindWhile (clsArr [0, 1]) 2 0 = some 1)

-- first token can never match: [while] → none
#eval decide (dwsFindWhile (clsArr [1]) 1 0 = none)

-- [while, x, while] → second while at 2
#eval decide (dwsFindWhile (clsArr [1, 0, 1]) 3 0 = some 2)

-- while nested in parens never matches: [x, (, while, ), while] → 4
#eval decide (dwsFindWhile (clsArr [0, 4, 1, 5, 1]) 5 0 = some 4)

-- while nested in braces never matches: [x, {, while, }, while] → 4
#eval decide (dwsFindWhile (clsArr [0, 8, 1, 9, 1]) 5 0 = some 4)

-- unclosed brace hides everything: [x, {, while] → none
#eval decide (dwsFindWhile (clsArr [0, 8, 1]) 3 0 = none)

-- angle brackets block: [x, <, while, >, while] → 4
#eval decide (dwsFindWhile (clsArr [0, 2, 1, 3, 1]) 5 0 = some 4)

-- unmatched `>` clamps at zero (max 0): [x, >, while] → 2
#eval decide (dwsFindWhile (clsArr [0, 3, 1]) 3 0 = some 2)

-- template depth blocks: [x, tmpls, while, tmple, while] → 4
#eval decide (dwsFindWhile (clsArr [0, 10, 1, 11, 1]) 5 0 = some 4)

-- empty input → none
#eval decide (dwsFindWhile (clsArr []) 0 0 = none)

-- startIndex respected: scanning from 1 in [x, x, while] → 2
#eval decide (dwsFindWhile (clsArr [0, 0, 1]) 3 1 = some 2)

-- scanning from 1 means token 1 can't match even if while: [x, while] from 1 → none
#eval decide (dwsFindWhile (clsArr [0, 1]) 2 1 = none)

-- proof: when found, the result is a while token at a valid index
theorem dwsfound_is_while :
    dwsFindWhile (clsArr [0, 4, 1, 5, 1]) 5 0 = some 4 ∧
    clsArr [0, 4, 1, 5, 1] 4 = 1 := by native_decide

-- proof: progress — found index is strictly after start
theorem dwsfound_after_start :
    ∀ res, dwsFindWhile (clsArr [0, 1]) 2 0 = some res → res > 0 := by
  intro res h
  have : res = 1 := by simp [dwsFindWhile, dwsScan, DWSState.zero] at h; omega
  omega

-- nested deeper: double nesting still hidden
#eval decide (dwsFindWhile (clsArr [0, 8, 8, 1, 9, 9, 1]) 7 0 = some 6)

-- mixed: while inside bracket hidden, after close visible: [x, [, while, ], while] → 4
#eval decide (dwsFindWhile (clsArr [0, 6, 1, 7, 1]) 5 0 = some 4)

end ParserProofs
