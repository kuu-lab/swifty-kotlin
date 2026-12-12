import ParserProofs.SemaOverrideDispatch

namespace ParserProofs.Tests.ArgumentMapping

open ParserProofs

private def positional : AMArg :=
  { labelPresent := false, valueParamRes := 0, ctxParamRes := 0, spread := false,
    trailingExplicit := false, trailingMarker := false, bindsToLast := false, callable := false }
private def named (res : Nat) : AMArg := { positional with labelPresent := true, valueParamRes := res }

private def params (vararg hasDefault callableType : List Bool) : AMParams :=
  { vararg := vararg.toArray, hasDefault := hasDefault.toArray, callableType := callableType.toArray }

-- Two positional arguments bind the first two parameters in order.
example : amScan (params [false, false] [false, false] [false, false]) 2 2 [positional, positional] =
    .success [(0, 0), (1, 1)] := by native_decide

-- A named argument binds its resolved parameter regardless of position
-- (the remaining parameter is covered by its default).
example : amScan (params [false, false] [true, false] [false, false]) 2 1 [named 2] =
    .success [(0, 1)] := by native_decide

-- In-order positional arguments after a named one are allowed (Kotlin 1.4+ mixing).
example : amScan (params [false, false] [false, false] [false, false]) 2 2 [named 1, positional] =
    .success [(0, 0), (1, 1)] := by native_decide

-- Duplicate binding of a fixed parameter is rejected.
example : amScan (params [false, false] [false, false] [false, false]) 2 2 [named 1, named 1] =
    .failure := by native_decide

-- Missing required parameter is reported with its index+1.
example : amScan (params [false, false] [false, false] [false, false]) 2 0 [] =
    .missingParameterValue 1 := by native_decide

-- Defaults cover unbound parameters.
example : amScan (params [false, false] [false, true] [false, false]) 2 1 [positional] =
    .success [(0, 0)] := by native_decide

-- A lone vararg parameter captures repeated positional arguments.
example : amScan (params [true] [false] [false]) 1 2 [positional, positional] =
    .success [(0, 0), (1, 0)] := by native_decide

-- Vararg is skipped when trailing required parameters need the remaining arguments.
example : amScan (params [true, false] [false, false] [false, false]) 2 2 [positional, positional] =
    .success [(0, 0), (1, 1)] := by native_decide

-- Positional arguments after a named one in order are allowed.
example : amScan (params [false, false] [false, false] [false, false]) 2 2
    [positional, named 2] = .success [(0, 0), (1, 1)] := by native_decide

private def ctxNamed (vres cres : Nat) : AMArg := { positional with labelPresent := true, valueParamRes := vres, ctxParamRes := cres }

-- Context arguments are extracted and value indices compacted.
example : amContextPass [positional, ctxNamed 0 1] =
    some ([(1, 0)], [0]) := by native_decide

-- Duplicate context targets are rejected.
example : amContextPass [ctxNamed 0 1, ctxNamed 0 1] = none := by native_decide

-- KEEP-448: a positional argument after an explicit context argument fails.
example : amContextPass [ctxNamed 0 1, positional] = none := by native_decide

example : amResolveContextLabel [0, 7, 7, 8] 7 = 2 := by decide
example : amResolveContextLabel [0, 7, 7, 8] 0 = 0 := by decide
example : amResolveContextLabel [0, 7, 7, 8] 9 = 0 := by decide

example : amExplicitContextMapping [named 0, ctxNamed 0 2, positional, ctxNamed 0 4] =
    some [(1, 1), (3, 3)] := by native_decide
example : amExplicitContextMapping [ctxNamed 0 2, positional, ctxNamed 0 2] = none := by native_decide
example : amExplicitContextMapping [ctxNamed 0 2, positional] = some [(0, 1)] := by native_decide

-- No context arguments: all indices compact through.
example : amContextPass [positional, positional] = some ([], [0, 1]) := by native_decide

-- Mapping indices are disjoint and in range (the ticket's central properties).
example : amScan (params [false, false, false] [false, false, false] [false, false, false]) 3 3
    [positional, positional, positional] = .success [(0, 0), (1, 1), (2, 2)] := by native_decide

-- Spread on a non-vararg parameter is rejected.
example : amScan (params [false] [false] [false]) 1 1
    [{ positional with spread := true }] = .failure := by native_decide

-- bindsToLastParameter on a non-final argument is rejected.
example : amScan (params [false, false] [false, false] [false, false]) 2 2
    [{ positional with bindsToLast := true }, positional] = .failure := by native_decide

example : amCallableValueOrder 3 3 #[2, 0, 1] = some #[1, 2, 0] := by native_decide
example : amCallableValueOrder 3 3 #[0, 1, 2] = some #[0, 1, 2] := by native_decide
example : amCallableValueOrder 3 2 #[2, 0, 1] = none := by native_decide
example : amCallableValueOrder 3 4 #[2, 0, 1] = none := by native_decide
example : amCallableValueOrder 3 3 #[0, 1] = none := by native_decide
example : amCallableValueOrder 3 3 #[0, 0, 2] = none := by native_decide
example : amCallableValueOrder 3 3 #[0, 1, 3] = none := by native_decide
example : amCallableValueOrder 0 0 #[] = none := by native_decide

end ParserProofs.Tests.ArgumentMapping
