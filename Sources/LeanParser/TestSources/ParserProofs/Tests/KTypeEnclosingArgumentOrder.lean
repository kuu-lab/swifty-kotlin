import ParserProofs.KTypeEnclosingArgumentOrder

namespace ParserProofs.Tests.KTypeEnclosingArgumentOrder

open ParserProofs.KTypeEnclosingArgumentOrder

-- Edge-case pinning, mirroring the product behavior case by case.

-- Multiple generic owners reverse the storage order tile by tile:
-- `[A, B]` for `Outer<A>.Middle<B>.Inner` becomes `[B, A]`.
example : reflectionOrder [1, 1] ['a', 'b'] = ['b', 'a'] := by decide

-- Three owners reverse fully; tiles keep their internal order.
example : reflectionOrder [1, 1, 1] [1, 2, 3] = [3, 2, 1] := by decide
example : reflectionOrder [2, 1] ['a', 'b', 'c'] = ['b', 'c', 'a'] := by decide

-- A non-generic owner consumes nothing, so for
-- `Outer<A>.NonGenericMiddle.Inner` the storage `[A]` is unchanged; in a
-- longer chain the skipped owner simply drops out of the tile sequence.
example : reflectionOrder [0, 1] ['a'] = ['a'] := by decide
example : reflectionOrder [1, 0, 2] ['a', 'b', 'c'] = ['c', 'a', 'b'] := by decide

-- An owner whose arity exceeds the remaining count is skipped exactly like a
-- non-generic owner — the case of generic ancestors beyond the inner chain.
example : reflectionOrder [5, 1] [0, 1] = [1, 0] := by decide
example : reflectionOrder [0, 1] ['a', 'b'] = reflectionOrder [5, 1] ['a', 'b'] := by decide

-- Elements never attributed to any owner keep their storage order and go
-- last, after every consumed tile.
example : reflectionOrder [1] ['a', 'b', 'c'] = ['c', 'a', 'b'] := by decide

-- With no owners at all, or only skipped ones, the whole input is remainder
-- and the order is unchanged.
example : reflectionOrder [] ['a', 'b'] = ['a', 'b'] := by decide
example : reflectionOrder [0, 0] ['x', 'y'] = ['x', 'y'] := by decide

-- The index plan agrees with the reordering element by element.
example : indexPlan [2, 1] 3 = [1, 2, 0] := by decide
example : indexPlan [1] 3 = [2, 0, 1] := by decide

end ParserProofs.Tests.KTypeEnclosingArgumentOrder
