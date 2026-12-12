import ParserProofs.FrontendExpressionsClosures

namespace ParserProofs.Tests

open ParserProofs

def mk (s e id : Nat) : IEEntry := ⟨s, e, id⟩

-- single containing entry.
example : ieScan #[mk 10 20 1] 15 = some 1 := by native_decide

-- nested entries: innermost (narrowest) wins.
example : ieScan #[mk 10 40 1, mk 12 20 2] 15 = some 2 := by native_decide

-- outside all ranges: no result.
example : ieScan #[mk 10 20 1] 25 = none := by native_decide

-- endpoints are inclusive.
example : ieScan #[mk 10 20 1] 10 = some 1 := by native_decide
example : ieScan #[mk 10 20 1] 20 = some 1 := by native_decide

-- same-width overlap: smallest ID wins.
example : ieScan #[mk 10 20 5, mk 10 20 3] 15 = some 3 := by native_decide

-- zero-width entry matches its own position.
example : ieScan #[mk 10 10 1] 10 = some 1 := by native_decide
example : ieScan #[mk 10 10 1] 11 = none := by native_decide

-- entries starting after the offset are excluded.
example : ieScan #[mk 10 20 1, mk 30 40 2] 15 = some 1 := by native_decide

-- wide outer + narrow inner + non-containing middle.
example : ieScan #[mk 0 100 1, mk 10 20 2, mk 50 60 3] 15 = some 2 := by native_decide

-- empty index.
example : ieScan (#[] : Array IEEntry) 10 = none := by native_decide

-- scan matches spec on a wider instance.
example : ieScan #[mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 =
    ieSpec [mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 := by native_decide

-- and the spec itself picks the narrowest with smallest id.
example : ieSpec [mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 = some 3 := by native_decide

end ParserProofs.Tests
