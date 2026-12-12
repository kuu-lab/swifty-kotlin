import ParserProofs.SemaReceiverExtension

namespace ParserProofs.Tests.ExtensionShadowFilter

open ParserProofs.ExtensionShadowFilter

private def row (id : Nat) (bundled : Bool) : ShadowCandidate :=
  { id := id
    fqName := 1
    receiver := 2
    params := 3
    returnType := 4
    typeParamArity := 0
    isSuspend := false
    isBundled := bundled
    signaturePresent := true }

private def userRow (id : Nat) : ShadowCandidate := row id false
private def bundledRow (id : Nat) : ShadowCandidate := row id true

-- A user-side twin suppresses the bundled copy regardless of relative order.
example : survivorIndices [userRow 1, bundledRow 2] = [0] := by native_decide
example : survivorIndices [bundledRow 2, userRow 1] = [1] := by native_decide

-- A bundled candidate without any user twin survives.
example : survivorIndices [bundledRow 2] = [0] := by native_decide
example : shadowFilter [bundledRow 2] = [bundledRow 2] := by native_decide

-- Duplicate entries of one symbol never suppress each other.
example : survivorIndices [bundledRow 2, bundledRow 2] = [0, 1] := by native_decide
example : survivorIndices [userRow 1, userRow 1] = [0, 1] := by native_decide

-- Two distinct bundled copies of the same signature are both suppressed by
-- one user twin, keeping input order for the survivor.
example : survivorIndices [bundledRow 2, userRow 1, bundledRow 3] = [1] := by native_decide

-- A user twin whose signature failed to resolve does not suppress.
example : survivorIndices [bundledRow 2, { userRow 1 with signaturePresent := false }] = [0, 1] := by
  native_decide

-- A bundled candidate whose own signature is missing is never matched and
-- survives even when a user-side signature twin exists.
example : survivorIndices [{ bundledRow 2 with signaturePresent := false }, userRow 1] = [0, 1] := by
  native_decide

-- Each compared component is load-bearing: differing in exactly one field
-- leaves the bundled candidate alive.
example : survivorIndices [bundledRow 2, { userRow 1 with fqName := 9 }] = [0, 1] := by native_decide
example : survivorIndices [bundledRow 2, { userRow 1 with receiver := 9 }] = [0, 1] := by native_decide
example : survivorIndices [bundledRow 2, { userRow 1 with params := 9 }] = [0, 1] := by native_decide
example : survivorIndices [bundledRow 2, { userRow 1 with returnType := 9 }] = [0, 1] := by native_decide
example : survivorIndices [bundledRow 2, { userRow 1 with typeParamArity := 1 }] = [0, 1] := by
  native_decide
example : survivorIndices [bundledRow 2, { userRow 1 with isSuspend := true }] = [0, 1] := by
  native_decide

-- An exact match in every component still suppresses when the arity and the
-- suspend flag line up.
example : survivorIndices [
    { userRow 1 with typeParamArity := 2, isSuspend := true },
    { bundledRow 2 with typeParamArity := 2, isSuspend := true }] = [0] := by native_decide

-- Bundled entries never suppress one another, and unrelated user entries
-- survive alongside suppressed bundled copies.
example : survivorIndices [bundledRow 2, bundledRow 3, userRow 1, { userRow 4 with fqName := 7 }] =
    [2, 3] := by native_decide

-- Empty input filters to empty output.
example : survivorIndices [] = [] := by native_decide
example : shadowFilter ([] : List ShadowCandidate) = [] := by native_decide

end ParserProofs.Tests.ExtensionShadowFilter
