import ParserProofs.Runtime.LombokRuntime
import ParserProofs.CompilerPluginsCore
import ParserProofs.Runtime.ParcelRuntime
import ParserProofs.ComposePlans
import ParserProofs.Runtime.CompilerPluginsCoreRuntime
import ParserProofs.Runtime.DescriptionTransport

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section

/-! ## All-open and plugin option byte readers -/

namespace ParserProofs.Tests.PluginTransport

open ParserProofs.Runtime.DescriptionTransport (pushU64LE pushStringFrame)

private def entity (kind parent privateFlag flags : Nat) (annotations : List String) : ByteArray :=
  annotations.foldl pushStringFrame
    ([kind, parent, privateFlag, flags, annotations.length].foldl pushU64LE ByteArray.empty)

private def openBytes := pushStringFrame (pushU64LE ByteArray.empty 1) "Ann" ++
  pushU64LE ByteArray.empty 2 ++ entity 0 0 0 0 ["Ann"] ++ entity 1 1 0 0 []

#guard (ParserProofs.Runtime.AllOpenSelection.run ⟨openBytes⟩).words == #[2,0,1]
#guard (ParserProofs.Runtime.AllOpenSelection.run ⟨openBytes ++ ByteArray.mk #[0]⟩).words == #[0]
#guard (ParserProofs.Runtime.AllOpenSelection.run ⟨openBytes.extract 0 (openBytes.size - 1)⟩).words == #[0]
#guard (ParserProofs.Runtime.AllOpenSelection.run ⟨pushU64LE ByteArray.empty 0xFFFFFFFFFFFFFFFF⟩).words == #[0]
#guard (ParserProofs.Runtime.AllOpenSelection.run ⟨pushU64LE (pushU64LE ByteArray.empty 1) 1 ++ ByteArray.mk #[0xFF]⟩).words == #[0]

private def flags := pushStringFrame (pushU64LE ByteArray.empty 1) "plugin:a:b=c"

#guard (ParserProofs.Runtime.PluginOptions.run ⟨flags⟩).words == #[35,1,1,0x161,0x16200,0x630000]
#guard (ParserProofs.Runtime.PluginOptions.run ⟨pushU64LE ByteArray.empty 0⟩).words == #[8,0]
#guard (ParserProofs.Runtime.PluginOptions.run ⟨flags ++ ByteArray.mk #[0]⟩).words == #[0]
#guard (ParserProofs.Runtime.PluginOptions.run ⟨pushU64LE (pushU64LE ByteArray.empty 1) 0xFFFFFFFFFFFFFFFF⟩).words == #[0]

private def selectionEntities : List ParserProofs.AllOpenSelection.Entity := [
  ⟨0, 0, false, 0, ["Ann"]⟩,
  ⟨1, 1, false, 0, []⟩,
  ⟨0, 1, false, 0, ["Ann"]⟩,
  ⟨2, 3, true, 0, []⟩,
  ⟨2, 3, false, 1, []⟩,
  ⟨0, 0, false, 2, ["Ann"]⟩,
  ⟨0, 0, false, 4, ["Ann"]⟩,
  ⟨0, 0, false, 8, ["Ann"]⟩,
  ⟨2, 3, false, 0, []⟩,
  ⟨3, 1, false, 0, []⟩]

#guard ParserProofs.AllOpenSelection.classIndexes ["Ann"] selectionEntities == [0,2]
#guard ParserProofs.AllOpenSelection.memberIndexes [0,2] selectionEntities == [1,2,8]
#guard ParserProofs.AllOpenSelection.selectOpen ["Ann"] selectionEntities == [0,2,1,2,8]
#guard ParserProofs.AllOpenSelection.classIndexes ["Ann","Ann"] selectionEntities == [0,2]
#guard ParserProofs.AllOpenSelection.memberIndexes [2,0,2] selectionEntities == [1,2,8]
#guard ParserProofs.AllOpenSelection.selectOpen [] selectionEntities == []
#guard ParserProofs.AllOpenSelection.selectOpen ["Ann"] [] == []

end ParserProofs.Tests.PluginTransport

end

section
namespace ParserProofs.Tests.ComposableContext

open ParserProofs.ComposableContext

example : evaluate #[] false false false false = ⟨false, false⟩ := by decide
example : evaluate #[] true true true false = ⟨true, true⟩ := by decide
example : evaluate #[] true false true true = ⟨true, false⟩ := by decide
example : evaluate #[composableBit] false false false false = ⟨true, false⟩ := by decide
example : evaluate #[composableBit, 0] true true true false = ⟨false, false⟩ := by decide
example : evaluate #[composableBit + disallowedBit] true true true false = ⟨false, false⟩ := by decide
example : evaluate #[inlineLambdaBit] true true false false = ⟨true, false⟩ := by decide
example : evaluate #[inlineAnonymousFunctionBit] true true false false = ⟨true, false⟩ := by decide

end ParserProofs.Tests.ComposableContext
end

section
namespace ParserProofs.Tests.LombokPropertyByteKeys

open ParserProofs.Runtime.DescriptionTransport (pushU64LE)
open ParserProofs.Runtime.LombokPropertySelection

private def frame (b : ByteArray) := pushU64LE ByteArray.empty b.size ++ b
private def property (b : ByteArray) (inc exc valid : UInt8) :=
  frame b ++ ByteArray.mk #[inc,exc,valid]
private def names (values : List ByteArray) :=
  values.foldl (fun out value => out ++ frame value) (pushU64LE ByteArray.empty values.length)
private def wire (properties : List ByteArray) (ofNames excluded : List ByteArray) (only : UInt8) :=
  properties.foldl (· ++ ·) (pushU64LE ByteArray.empty properties.length) ++
    names ofNames ++ names excluded ++ ByteArray.mk #[only]

private def a := ByteArray.mk #[0xff,0,0x80]
private def b := ByteArray.mk #[0xff,0,0x81]
private def c := ByteArray.mk #[0xff,0,0x80,0]
private def properties :=
  [property a 0 1 1, property b 2 0 1, property a 0 0 255, property c 1 0 0,
   property ByteArray.empty 0 0 1]

#guard (run ⟨wire properties [a,a] [a,b] 255⟩).words == #[1,2,0,2]
#guard (run ⟨wire properties [b,c] [] 0⟩).words == #[1,1,1]
#guard (run ⟨wire properties [] [b] 0⟩).words == #[1,2,2,4]
#guard (run ⟨wire properties [] [] 255⟩).words == #[1,1,1]
#guard (run ⟨wire properties [ByteArray.empty] [] 0⟩).words == #[1,1,4]
#guard (run ⟨wire [] [] [] 0⟩).words == #[1,0]
#guard (run ⟨wire properties [] [] 0 ++ ByteArray.mk #[0]⟩).words == #[0]
#guard (run ⟨(wire properties [] [] 0).extract 0 ((wire properties [] [] 0).size - 1)⟩).words == #[0]
#guard (run ⟨pushU64LE (pushU64LE ByteArray.empty 1) 65536⟩).words == #[0]

end ParserProofs.Tests.LombokPropertyByteKeys
end

section
/-
Tests for the serializer mask plan: disjointness and coverage of
required/optional, default-bit fidelity, and the missing-field decision,
all decided by exhaustive evaluation over the 0/1/31-element boundaries.
-/

namespace ParserProofs.Tests

open ParserProofs

def noDefault (_ : Nat) : Bool := false
def allDefault (_ : Nat) : Bool := true
def evenDefault (i : Nat) : Bool := i % 2 == 0

-- allMask boundaries
example : smAllMask 0 = 0 := by decide
example : smAllMask 1 = 1 := by decide
example : smAllMask 31 = 0x7FFFFFFF := by decide
example : smAllMask 32 = 0xFFFFFFFF := by decide
example : smAllMask 40 = 0xFFFFFFFF := by decide

-- optionalMask accumulates exactly the flagged positions
example : smOptionalMask 3 noDefault = 0 := by decide
example : smOptionalMask 3 allDefault = 7 := by decide
example : smOptionalMask 5 evenDefault = 0b10101 := by decide
example : smOptionalMask 0 allDefault = 0 := by decide

-- required and optional are disjoint and cover all, exhaustively for small counts
example : (List.range 6).all (fun count =>
  (List.range 64).all (fun flags =>
    let hasDefault := fun i => (flags >>> i) &&& 1 == 1
    let (all, optional, required) := smPlan count hasDefault
    (required &&& optional) == 0 && (required + optional) == all)) := by decide

-- required is empty exactly when everything is optional
example : smPlan 4 allDefault = (15, 15, 0) := by decide
example : smPlan 4 noDefault = (15, 0, 15) := by decide

-- default bits are exactly the unread optional bits
example : smDefaults 0b0101 0b1111 = 0b1010 := by decide
example : (List.range 32).all (fun seen =>
  (List.range 32).all (fun optionalRaw =>
    let optional := optionalRaw &&& 0b11111
    let defaults := smDefaults seen optional
    (defaults &&& optional) == defaults && (defaults &&& seen) == 0)) := by decide

-- missing-field decision: fails iff some required bit is unread
example : smMissing 0b111 0b111 = false := by decide
example : smMissing 0b110 0b111 = true := by decide
example : smMissing 0b1000 0b0111 = true := by decide
example : (List.range 16).all (fun seen =>
  (List.range 16).all (fun required =>
    smMissing seen required == ((required - (seen &&& required)) != 0))) := by decide

end ParserProofs.Tests

section
namespace ParserProofs.Tests.LombokConfigWire

open ParserProofs.Runtime.LombokConfig (readFiles parseInput run)
open ParserProofs.Runtime.DescriptionTransport (pushU64LE pushStringFrame)

private def file (lines : List String) : ByteArray :=
  lines.foldl pushStringFrame (pushU64LE ByteArray.empty lines.length)

private def frame (files : List (List String)) : ByteArray :=
  files.foldl (fun bytes lines => bytes ++ file lines) (pushU64LE ByteArray.empty files.length)

private def sample := frame [[], ["lombok.accessors.fluent = true", "日本語"], [""]]

#guard readFiles ByteArray.empty 3 0 == some ([], 3)
#guard readFiles sample 8 3 == some ([[], ["lombok.accessors.fluent = true", "日本語"], [""]], sample.size)
#guard parseInput (frame []) == some []
#guard parseInput sample == some [[], ["lombok.accessors.fluent = true", "日本語"], [""]]
#guard (parseInput (sample ++ ⟨#[0]⟩)).isNone
#guard (parseInput (sample.extract 0 (sample.size - 1))).isNone
#guard (parseInput (pushU64LE ByteArray.empty 0xFFFFFFFFFFFFFFFF)).isNone
#guard (parseInput (pushU64LE (pushU64LE (pushU64LE ByteArray.empty 1) 1) 1 ++ ⟨#[255]⟩)).isNone
#guard (run ⟨sample ++ ⟨#[0]⟩⟩).words == #[1, 0]

end ParserProofs.Tests.LombokConfigWire
end

/-
Tests for the serializer property selection: eligibility filtering with
order preservation and the SerialName shaping rules.
-/

namespace ParserProofs.Tests

open ParserProofs

def ws (s : List Nat) : List Nat := s

-- shaping: plain names pass through
example : spShape [110, 97, 109, 101] = some [110, 97, 109, 101] := by decide
-- whitespace trimmed (space/tab/newline/CR)
example : spShape [32, 9, 97, 10, 13] = some [97] := by decide
-- value= removed anywhere, repeatedly
example : spShape [118, 97, 108, 117, 101, 61, 34, 120, 34] = some [120] := by decide
-- quoted strings are unquoted
example : spShape [34, 104, 105, 34] = some [104, 105] := by decide
-- lone quote is not unquoted
example : spShape [34, 97] = some [34, 97] := by decide
-- empty after shaping yields none
example : spShape [] = none := by decide
example : spShape [32, 32] = none := by decide
example : spShape [34, 34] = some [] := by decide
-- value= inside a larger token is also removed (replacingOccurrences semantics)
example : spShape [97, 118, 97, 108, 117, 101, 61, 98] = some [97, 98] := by decide

-- selection: first argument wins even when later ones exist
example : spSelectName 7 [[34, 120, 34], [34, 121, 34]] = Sum.inl [120] := by decide
-- empty-shaped argument keeps the property name rather than trying later args
example : spSelectName 7 [[32], [34, 121, 34]] = Sum.inr 7 := by decide
example : spSelectName 7 [] = Sum.inr 7 := by decide

-- scanning: ineligible children dropped, order preserved
example : spScan [⟨true, 1, []⟩, ⟨false, 2, []⟩, ⟨true, 3, []⟩] =
    [⟨1, none⟩, ⟨3, none⟩] := by decide
example : spScan [⟨true, 1, [[34, 120, 34]]⟩] = [⟨1, some [120]⟩] := by decide
example : spScan [] = [] := by decide
-- eligibility false everywhere yields empty
example : spScan [⟨false, 1, []⟩, ⟨false, 2, []⟩] = [] := by decide
-- selection preserves input order even with mixed shaping
example : spScan [⟨true, 5, []⟩, ⟨true, 6, [[34, 97, 34]]⟩, ⟨true, 7, []⟩] =
    [⟨5, none⟩, ⟨6, some [97]⟩, ⟨7, none⟩] := by decide

-- Quoted empty is present; a failed first argument does not fall through.
example : ParserProofs.spSelectName 7 [[34,34], [34,121,34]] = Sum.inl [] := by decide
example : ParserProofs.spScan [⟨true, 7, [[34,34], [34,121,34]]⟩,
    ⟨true, 8, [[32], [34,121,34]]⟩] = [⟨7, some []⟩, ⟨8, none⟩] := by decide

-- ASCII trim is not a Unicode/vertical-tab whitespace expansion.
#guard ParserProofs.spTrim [32,9,11,160,32,13] == [11,160]
#guard ParserProofs.spTrim [32,9,10,13] == []

#guard (ParserProofs.Runtime.SerializerProperties.run ⟨#[0]⟩).words == #[0]
#guard (ParserProofs.Runtime.SerializerProperties.run ⟨#[1,1,7,0]⟩).words == #[1,7,0,0]
#guard (ParserProofs.Runtime.SerializerProperties.run ⟨#[1,1,7,2,2,34,34,3,34,121,34]⟩).words ==
  #[1,7,1,0]
#guard (ParserProofs.Runtime.SerializerProperties.run ⟨#[1,1,7,2,1,32,3,34,121,34]⟩).words ==
  #[1,7,0,0]
#guard (ParserProofs.Runtime.SerializerProperties.run ⟨#[1,1,7,1,6,118,97,108,117,101,61]⟩).words ==
  #[1,7,0,0]
#guard (ParserProofs.Runtime.SerializerProperties.run ⟨#[3,1,5,0,0,6,1,1,120,1,7,1,3,34,97,34]⟩).words ==
  #[2,5,0,0,7,1,1,97]
#guard (ParserProofs.Runtime.SerializerProperties.run ⟨#[1,2,7,1,6,32,9,11,160,10,13]⟩).words ==
  #[1,7,1,2,11,160]

end ParserProofs.Tests
end


section

/-! ## ParcelizeEligibility byte transport -/

namespace ParserProofs.Tests.ParcelizeEligibilityWire

open ParserProofs.Runtime.ParcelizeEligibility
open ParserProofs.Runtime.DescriptionTransport (pushStringFrame pushU64LE)

private def nodeBytes (fq simple : String) (edges : List Nat) : ByteArray :=
  edges.foldl pushU64LE (pushU64LE (pushStringFrame (pushStringFrame ByteArray.empty fq) simple) edges.length)

private def graphBytes (kind inner origin : Nat) (nodes : List ByteArray) : ByteArray :=
  nodes.foldl (· ++ ·) (pushU64LE (pushU64LE (pushU64LE (pushU64LE ByteArray.empty kind) inner) origin) nodes.length)

private def validGraph : ByteArray :=
  graphBytes 1 0 0 [nodeBytes "Example" "Example" [1], nodeBytes "android.os.Parcelable" "Parcelable" []]

#guard (run ⟨validGraph⟩).words == #[1]
#guard (run ⟨validGraph ++ ByteArray.mk #[0]⟩).words == #[0]
#guard (run ⟨validGraph.extract 0 (validGraph.size - 1)⟩).words == #[0]
#guard (run ⟨graphBytes 1 0 0 [nodeBytes "Example" "Example" []]⟩).words == #[484]
#guard (run ⟨graphBytes 1 1 0 []⟩).words == #[486]
#guard (run ⟨graphBytes 2 0 0 []⟩).words == #[485]
#guard (run ⟨graphBytes 1 0 9 []⟩).words == #[0]
#guard (run ⟨graphBytes 1 0 0 [pushU64LE ByteArray.empty 2 ++ ByteArray.mk #[0xFF, 0xFE]]⟩).words == #[0]

end ParserProofs.Tests.ParcelizeEligibilityWire

end

section
namespace ParserProofs.Tests.PowerAssertCaptureWire

#guard ParserProofs.PowerAssertCaptures.sliceWords #[8, 9, 10] 1 2 == #[9, 10]
#guard ParserProofs.PowerAssertCaptures.sliceWords #[8, 9, 10] 2 4 == #[10, 0, 0, 0]
#guard ParserProofs.PowerAssertCaptures.sliceWords #[8, 9, 10] (2^130) 2 == #[0, 0]
#guard ParserProofs.PowerAssertCaptures.sliceWords #[8, 9, 10] (2^130) 0 == #[]

private def captureWire (words : Array UInt64) : UInt8 × Array UInt64 :=
  let result := ParserProofs.Runtime.PowerAssertCaptures.run ⟨words, 0, 0⟩
  (result.valid, result.captures)

#guard captureWire #[1, 3, 42, 0, 1, 0, 0, 0, 1, 1, 1, 1, 1, 97] == (1, #[42, 0])
#guard captureWire #[1, 3, 43, 1, 2, 0, 0, 0, 1, 2, 2, 2, 1, 3, 195, 169, 97] == (1, #[43, 1])
#guard captureWire #[1, 3, 42, 0, 1, 0, 0, 0, 1, 0, 0, 0] == (1, #[])
#guard captureWire #[1, 3, 42, 0, 1, 0, 0, 0, 1, 1, 1, 2, 1, 97] == (0, #[])
#guard captureWire #[1, 3, 42, 0, 1, 0, 0, 0, 1, 1, 0, 0] == (0, #[])
#guard captureWire #[1, 3, 42, 0, 1, 0, 0, 0, 1, 1, 1, 1, 1, 256] == (0, #[])
#guard captureWire #[1, 3, 42, 0, 1, 0, 0, 0, 1, 1, 1, 1, 1, 97, 0] == (0, #[])
#guard captureWire #[1, 3, 42, 0, 1, 0, 0, 0, 1, 1, 1, 1, 1] == (0, #[])

end ParserProofs.Tests.PowerAssertCaptureWire
end

section
namespace ParserProofs.Tests.PluginOptionFirstByte

#guard ParserProofs.PluginOptions.findByte [] 0 0 == none
#guard ParserProofs.PluginOptions.findByte [1, 2, 1, 0] 0 1 == some 0
#guard ParserProofs.PluginOptions.findByte [1, 2, 1, 0] 1 1 == some 2
#guard ParserProofs.PluginOptions.findByte [1, 2, 1, 0] 2 0 == some 3
#guard ParserProofs.PluginOptions.findByte [1, 2, 1, 0] 4 0 == none
#guard ParserProofs.PluginOptions.findByte [1, 2, 1, 0] 100 0 == none
#guard ParserProofs.PluginOptions.findByte [1, 2, 1, 0] 1 3 == none
#guard ParserProofs.PluginOptions.findByte [255, 0, 255] 1 255 == some 2

-- The independent public fuel-bounded helper preserves its zero-default behavior.
#guard ParserProofs.PluginOptions.findByteLoop [] 5 6 0 1 == some 5
#guard ParserProofs.PluginOptions.findByteLoop [1, 2, 1] 1 3 1 1 == none

end ParserProofs.Tests.PluginOptionFirstByte
end
