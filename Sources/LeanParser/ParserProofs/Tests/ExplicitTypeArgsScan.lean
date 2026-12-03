import ParserProofs.ExplicitTypeArgsScan

namespace ParserProofs.Tests

open ParserProofs

def t (cls width : Nat) : Nat × Nat := (cls, width)

-- `f<T>` — single type of width 1, close at 2.
example : etScan [t 1 0, t 0 1, t 2 0] = .success 3 [1] := by native_decide

-- `f<T, U>` — two types.
example : etScan [t 1 0, t 0 1, t 3 0, t 0 1, t 2 0] = .success 5 [1, 3] := by native_decide

-- `<>` empty list rejected.
example : etScan [t 1 0, t 2 0] = .failure := by native_decide

-- trailing comma `f<T,>` accepted.
example : etScan [t 1 0, t 0 1, t 3 0, t 2 0] = .success 4 [1] := by native_decide

-- EOF after `<` fails.
example : etScan [t 1 0] = .failure := by native_decide

-- EOF after type fails.
example : etScan [t 1 0, t 0 1] = .failure := by native_decide

-- failed type parse (width 0) fails.
example : etScan [t 1 0, t 0 0, t 2 0] = .failure := by native_decide

-- missing comma between types fails.
example : etScan [t 1 0, t 0 1, t 0 1, t 2 0] = .failure := by native_decide

-- multi-width type (e.g. `List<Int>` width 5).
example : etScan [t 1 0, t 0 5, t 0 0, t 0 0, t 0 0, t 0 0, t 2 0] = .success 7 [1] := by native_decide

-- no leading `<` fails.
example : etScan [t 0 1, t 2 0] = .failure := by native_decide

-- EOF after comma fails.
example : etScan [t 1 0, t 0 1, t 3 0] = .failure := by native_decide

-- `f<T,U,V>` three types.
example : etScan [t 1 0, t 0 1, t 3 0, t 0 1, t 3 0, t 0 1, t 2 0] = .success 7 [1, 3, 5] := by native_decide

end ParserProofs.Tests
