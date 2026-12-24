import ParserProofs.SemaOverrideDispatch
import ParserProofs.Runtime.SemaOverrideDispatchRuntime

section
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
    .failure := by decide +kernel

-- Missing required parameter is reported with its index+1.
example : amScan (params [false, false] [false, false] [false, false]) 2 0 [] =
    .missingParameterValue 1 := by decide +kernel

-- Defaults cover unbound parameters.
example : amScan (params [false, false] [false, true] [false, false]) 2 1 [positional] =
    .success [(0, 0)] := by decide +kernel

-- A lone vararg parameter captures repeated positional arguments.
example : amScan (params [true] [false] [false]) 1 2 [positional, positional] =
    .success [(0, 0), (1, 0)] := by decide +kernel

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
    [{ positional with spread := true }] = .failure := by decide +kernel

-- bindsToLastParameter on a non-final argument is rejected.
example : amScan (params [false, false] [false, false] [false, false]) 2 2
    [{ positional with bindsToLast := true }, positional] = .failure := by decide

example : amCallableValueOrder 3 3 #[2, 0, 1] = some #[1, 2, 0] := by decide +kernel
example : amCallableValueOrder 3 3 #[0, 1, 2] = some #[0, 1, 2] := by decide +kernel
example : amCallableValueOrder 3 2 #[2, 0, 1] = none := by decide
example : amCallableValueOrder 3 4 #[2, 0, 1] = none := by decide
example : amCallableValueOrder 3 3 #[0, 1] = none := by decide
example : amCallableValueOrder 3 3 #[0, 0, 2] = none := by decide +kernel
example : amCallableValueOrder 3 3 #[0, 1, 3] = none := by decide +kernel
example : amCallableValueOrder 0 0 #[] = none := by decide

-- Generated transport preserves argument mapping status and original source order.
#guard (ParserProofs.Runtime.ArgumentMappingFFI.run ⟨#[1, 1, 0, 0, 0, 0, 0, 0, 0, 0]⟩).words ==
  #[2, 0, 0, 1, 0, 0]
#guard !(ParserProofs.Runtime.ArgumentMappingFFI.run ⟨#[0xffffffffffffffff, 0, 0, 0]⟩).valid
#guard (ParserProofs.Runtime.CallableValueOrderFFI.run ⟨#[3, 3, 2, 0, 1]⟩).order == #[1, 2, 0]
#guard (ParserProofs.Runtime.CallableValueOrderFFI.run ⟨#[0xffffffffffffffff, 0xffffffffffffffff]⟩).order.isEmpty

end ParserProofs.Tests.ArgumentMapping

end

section
namespace ParserProofs.Tests.PrimitiveFloorDivOverride

open ParserProofs.PrimitiveFloorDivOverride

private def applicableUser : CandidateFacts := {
  symbolFound := true
  accessible := true
  callShapeMatches := true
  originKnown := true
  originIsUser := true
  fqNameFirstIsKotlin := false
}

private def applicableStdlib : CandidateFacts := {
  applicableUser with
  originIsUser := false
  fqNameFirstIsKotlin := true
}

-- The packed word layout round-trips the user and stdlib representatives.
example : decodeCandidate (encodeCandidate applicableUser) = applicableUser := by decide
example : decodeCandidate (encodeCandidate applicableStdlib) = applicableStdlib := by decide

-- A primitive receiver accepts an applicable user extension and rejects stdlib facts.
example : hasUserExtension true #[encodeCandidate applicableUser] = true := by decide
example : hasUserExtension true #[encodeCandidate applicableStdlib] = false := by decide

-- The primitive-receiver gate dominates even a user candidate.
example : hasUserExtension false #[encodeCandidate applicableUser] = false := by decide

-- Missing origin falls back to the root kotlin FQName bit.
example : hasUserExtension true #[encodeCandidate { applicableUser with originKnown := false }] = true := by decide
example : hasUserExtension true #[encodeCandidate { applicableStdlib with originKnown := false }] = false := by decide

-- Visibility and call-shape applicability are mandatory before origin classification.
example : hasUserExtension true #[encodeCandidate { applicableUser with accessible := false }] = false := by decide
example : hasUserExtension true #[encodeCandidate { applicableUser with callShapeMatches := false }] = false := by decide

-- A rejected stdlib candidate is skipped, while the first successful user candidate is decisive.
example : hasUserExtension true #[encodeCandidate applicableStdlib, encodeCandidate applicableUser] = true := by decide
example : hasUserExtension true #[encodeCandidate applicableUser, encodeCandidate applicableStdlib] = true := by decide

end ParserProofs.Tests.PrimitiveFloorDivOverride

end

section
namespace ParserProofs.VirtualCallPlan.Tests
open ParserProofs.VirtualCallPlan

example : (plan 3 (.vtable 7) true).argumentPositions = [0, 1, 2] := rfl

end ParserProofs.VirtualCallPlan.Tests

end


namespace ParserProofs.Tests.DiamondSpecificity

open ParserProofs.DiamondOverride

private def provider (implementation branch owner depth : Nat) (concrete overrides : Bool) :
    InterfaceProvider := ⟨implementation, branch, owner, depth, concrete, overrides⟩

private def ancestors : Std.HashMap Nat (Std.HashSet Nat) :=
  ({} : Std.HashMap Nat (Std.HashSet Nat)).insert 2 (Std.HashSet.ofList [1])

private def inherits (child parent : Nat) : Bool :=
  child == 2 && parent == 1

private def uncovered (_ : Nat) : Bool := false

private def directDiamond : List InterfaceProvider :=
  [provider 10 1 1 0 true false, provider 20 2 2 0 true true,
   provider 10 2 1 1 true false]

-- Override ancestry removes the ancestor even when directly listed.
example : ParserProofs.DiamondOverride.decide inherits uncovered [] directDiamond = none := by decide
-- Exercise the compiled hash-map path, without introducing a proof axiom.
#guard decide (ParserProofs.Runtime.DiamondOverrideFFI.fastDecide ancestors uncovered [] directDiamond = none)

private def unevenDiamond : List InterfaceProvider :=
  [provider 10 1 3 1 true false, provider 20 2 4 0 true false]

-- An unrelated default reached through a longer path still conflicts.
#guard decide (ParserProofs.DiamondOverride.decide inherits uncovered [] unevenDiamond =
    some (.interfaces [1, 2]))
#guard decide (ParserProofs.Runtime.DiamondOverrideFFI.fastDecide ancestors uncovered [] unevenDiamond =
    some (.interfaces [1, 2]))

-- Multiple paths to a single implementation are not competing overrides.
private def commonProvider : List InterfaceProvider :=
  [provider 10 1 3 1 true false, provider 10 2 3 1 true false]
#guard decide (ParserProofs.Runtime.DiamondOverrideFFI.fastDecide ancestors uncovered [] commonProvider = none)

-- Keep an abstract/concrete conflict between unrelated interfaces.
private def mixedProviders : List InterfaceProvider :=
  [provider 10 1 3 0 false false, provider 20 2 4 0 true false]
#guard decide (ParserProofs.Runtime.DiamondOverrideFFI.fastDecide ancestors uncovered [] mixedProviders =
    some (.interfaces [1, 2]))


-- Compare the indexed runtime path with the pure ancestry predicate over
-- a small exhaustive set of provider subsets, including duplicate
-- declarations, several overrides, covered interfaces and a superclass.
private def subsets {α : Type} : List α → List (List α)
  | [] => [[]]
  | x :: xs => let rest := subsets xs; rest ++ rest.map (x :: ·)

private def deeperAncestors : Std.HashMap Nat (Std.HashSet Nat) :=
  ancestors.insert 3 (Std.HashSet.ofList [1, 2])

private def possibleProviders : List InterfaceProvider :=
  [provider 10 1 1 0 true false, provider 10 2 1 1 true false,
   provider 20 2 2 0 true true, provider 21 2 2 0 false true,
   provider 30 3 3 1 true true, provider 40 4 4 0 true false,
   provider 41 4 4 0 false false]

#guard ([{}, ancestors, deeperAncestors] : List (Std.HashMap Nat (Std.HashSet Nat))).all fun graph =>
  (subsets possibleProviders).all fun providers =>
    ([[], [1], [2, 3]] : List (List Nat)).all fun coveredOwners =>
      ([[], [99]] : List (List Nat)).all fun superclass =>
        let isCovered := fun owner => coveredOwners.contains owner
        let inheritsOwner := fun child parent => (graph.getD child {}).contains parent
        decide (ParserProofs.Runtime.DiamondOverrideFFI.fastDecide graph isCovered superclass providers =
          ParserProofs.DiamondOverride.decide inheritsOwner isCovered superclass providers)

end ParserProofs.Tests.DiamondSpecificity


section
namespace ParserProofs.Tests.NominalInvokeArityBinding

open ParserProofs.Runtime.NominalInvokeApplicabilityFFI

#guard (run ⟨0, 1, 255, 0⟩).isMatch
#guard !(run ⟨0, 2, 255, 0⟩).isMatch
#guard (run ⟨2, 0, 0, 255⟩).isMatch
#guard !(run ⟨2, 2, 0, 0⟩).isMatch
#guard (run ⟨0xffffffffffffffff, 0xffffffffffffffff, 1, 0⟩).isMatch

end ParserProofs.Tests.NominalInvokeArityBinding
end
