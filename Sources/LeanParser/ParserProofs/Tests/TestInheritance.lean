import ParserProofs.TestInheritance

namespace ParserProofs.Tests

open ParserProofs

-- bit assignments: 1=Test, 2=Ignore, 4=Before, 8=After
def testBit := 1
def ignoreBit := 2
def lifecycle := 1 + 2 + 4 + 8

def mkM (id nameId priv tags : Nat) : TIMethod := ⟨id, nameId, priv == 1, tags⟩
def mkD (nameId ov pe rn ce tags : Nat) : TIDecl := ⟨nameId, ov == 1, pe == 1, rn == 1, ce == 1, tags⟩

-- no match: nothing removed, declaration tags pass through.
example : (tiApply [mkM 10 1 0 5] (mkD 2 1 1 1 1 4) testBit ignoreBit lifecycle) =
    ⟨[], 4, true⟩ := by decide

-- matching override removes the inherited method.
example : (tiApply [mkM 10 1 0 5] (mkD 1 1 1 1 1 4) testBit ignoreBit lifecycle).removeIds = [10] := by
  decide

-- private inherited methods are not overridden.
example : (tiApply [mkM 10 1 1 5] (mkD 1 1 1 1 1 4) testBit ignoreBit lifecycle).removeIds = [] := by
  decide

-- non-override declarations never override.
example : (tiApply [mkM 10 1 0 5] (mkD 1 0 1 1 1 4) testBit ignoreBit lifecycle).removeIds = [] := by
  decide

-- declarations with parameters never override.
example : (tiApply [mkM 10 1 0 5] (mkD 1 1 0 1 1 4) testBit ignoreBit lifecycle).removeIds = [] := by
  decide

-- explicit Test with Ignore: kept ignored.
example : (tiApply [] (mkD 1 1 1 1 1 3) testBit ignoreBit lifecycle).annotations &&& 2 = 2 := by
  decide

-- inherited Ignore flows through the nearest Test-carrying overridden method.
example : (tiApply [mkM 10 1 0 3] (mkD 1 1 1 1 1 4) testBit ignoreBit lifecycle).annotations &&& 2 = 2 := by
  decide

-- explicit Test without Ignore clears the inherited Ignore.
example : (tiApply [mkM 10 1 0 3] (mkD 1 1 1 1 1 1) testBit ignoreBit lifecycle).annotations &&& 2 = 0 := by
  decide

-- override without Test inherits Ignore from the overridden Test method.
example : (tiApply [mkM 10 1 0 3] (mkD 1 1 1 1 1 4) testBit ignoreBit lifecycle).kept = true := by
  decide

-- method with no lifecycle annotations is dropped.
example : (tiApply [] (mkD 1 1 1 1 1 0) testBit ignoreBit lifecycle).kept = false := by
  decide

-- tags union across multiple overridden methods.
example : (tiApply [mkM 10 1 0 4, mkM 11 1 0 8] (mkD 1 1 1 1 1 1) testBit ignoreBit lifecycle).annotations &&& (4+8) = 12 := by
  decide

-- order preservation: only overridden IDs are removed.
example : (tiApply [mkM 10 1 0 5, mkM 11 2 0 5, mkM 12 1 0 5] (mkD 1 1 1 1 1 4) testBit ignoreBit lifecycle).removeIds = [10, 12] := by
  decide

end ParserProofs.Tests
