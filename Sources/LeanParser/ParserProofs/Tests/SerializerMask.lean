/-
Tests for the serializer mask plan: disjointness and coverage of
required/optional, default-bit fidelity, and the missing-field decision,
all decided by exhaustive evaluation over the 0/1/31-element boundaries.
-/
import ParserProofs.CompilerPluginsCore

namespace ParserProofs.Tests

open ParserProofs

def noDefault (_ : Nat) : Bool := false
def allDefault (_ : Nat) : Bool := true
def evenDefault (i : Nat) : Bool := i % 2 == 0

-- allMask boundaries
example : smAllMask 0 = 0 := by native_decide
example : smAllMask 1 = 1 := by native_decide
example : smAllMask 31 = 0x7FFFFFFF := by native_decide
example : smAllMask 32 = 0xFFFFFFFF := by native_decide
example : smAllMask 40 = 0xFFFFFFFF := by native_decide

-- optionalMask accumulates exactly the flagged positions
example : smOptionalMask 3 noDefault = 0 := by native_decide
example : smOptionalMask 3 allDefault = 7 := by native_decide
example : smOptionalMask 5 evenDefault = 0b10101 := by native_decide
example : smOptionalMask 0 allDefault = 0 := by native_decide

-- required and optional are disjoint and cover all, exhaustively for small counts
example : (List.range 6).all (fun count =>
  (List.range 64).all (fun flags =>
    let hasDefault := fun i => (flags >>> i) &&& 1 == 1
    let (all, optional, required) := smPlan count hasDefault
    (required &&& optional) == 0 && (required + optional) == all)) := by native_decide

-- required is empty exactly when everything is optional
example : smPlan 4 allDefault = (15, 15, 0) := by native_decide
example : smPlan 4 noDefault = (15, 0, 15) := by native_decide

-- default bits are exactly the unread optional bits
example : smDefaults 0b0101 0b1111 = 0b1010 := by native_decide
example : (List.range 32).all (fun seen =>
  (List.range 32).all (fun optionalRaw =>
    let optional := optionalRaw &&& 0b11111
    let defaults := smDefaults seen optional
    (defaults &&& optional) == defaults && (defaults &&& seen) == 0)) := by native_decide

-- missing-field decision: fails iff some required bit is unread
example : smMissing 0b111 0b111 = false := by native_decide
example : smMissing 0b110 0b111 = true := by native_decide
example : smMissing 0b1000 0b0111 = true := by native_decide
example : (List.range 16).all (fun seen =>
  (List.range 16).all (fun required =>
    smMissing seen required == ((required - (seen &&& required)) != 0))) := by native_decide

end ParserProofs.Tests
