import ParserProofs.JsExportableToFile
import ParserProofs.Runtime.JsExportAndAnnotationRuntime
import ParserProofs.PlatformInterop
import ParserProofs.Runtime.PlatformInteropRuntime

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.JsExportableType

open ParserProofs.JsExportableType

private def u16le (value : Nat) : List UInt8 :=
  [UInt8.ofNat (value % 256), UInt8.ofNat (value / 256)]
private def encodeNode (node : TypeNode) : List UInt8 :=
  [UInt8.ofNat node.kind, UInt8.ofNat node.allowUnit]
    ++ u16le node.childStart ++ u16le node.childCount ++ [0, 0]
private def encodeEdge (index : Nat) : List UInt8 := u16le index

private def stringNode : TypeNode := ⟨kindString, 0, 0, 0⟩
private def innerArrayNode : TypeNode := ⟨kindKotlinArray, 0, 0, 1⟩
private def outerArrayNode : TypeNode := ⟨kindKotlinArray, 0, 1, 1⟩
private def nestedArrayNodes := [stringNode, innerArrayNode, outerArrayNode]
private def nestedArrayEdges := [0, 1]
private def nestedArrayBytes :=
  (nestedArrayNodes.map encodeNode).flatten ++ (nestedArrayEdges.map encodeEdge).flatten

example : isExportable nestedArrayBytes 3 2 = true := by decide

private def exportWords (nodes : List TypeNode) (edges : List Nat) : Array UInt64 :=
  let bytes := (nodes.map encodeNode).flatten ++ (edges.map encodeEdge).flatten
  (ParserProofs.Runtime.JsExportableType.run
    ⟨ByteArray.mk bytes.toArray, UInt64.ofNat nodes.length, UInt64.ofNat edges.length⟩).words

#guard exportWords [] [] == #[0]
#guard exportWords [] [0] == #[0]
#guard exportWords [⟨kindUnit,0,0,0⟩] [] == #[0]
#guard exportWords [⟨kindUnit,1,0,0⟩] [] == #[1]
#guard exportWords [stringNode, ⟨255,0,0,0⟩] [] == #[0]
#guard exportWords [⟨255,0,0,0⟩,stringNode] [] == #[1]
#guard exportWords nestedArrayNodes nestedArrayEdges == #[1]
#guard exportWords nestedArrayNodes [0,2] == #[0]
#guard exportWords [stringNode,innerArrayNode] [] == #[0]
#guard exportWords [stringNode,innerArrayNode] [65535] == #[0]
#guard exportWords [⟨kindCycle,0,0,0⟩,innerArrayNode] [0] == #[1]
#guard (ParserProofs.Runtime.JsExportableType.run
  ⟨ByteArray.mk (nestedArrayBytes.toArray.push 0),3,2⟩).words == #[0]
#guard (ParserProofs.Runtime.JsExportableType.run
  ⟨ByteArray.mk (nestedArrayBytes.toArray.extract 0 (nestedArrayBytes.length - 1)),3,2⟩).words == #[0]
#guard (ParserProofs.Runtime.JsExportableType.run
  ⟨ByteArray.empty,18446744073709551615,0⟩).words == #[0]

end ParserProofs.Tests.JsExportableType
end

section

/-! ## IntroducedAtPlansToVersion -/



section
namespace ParserProofs.Tests.IntroducedAtPlans

open ParserProofs.IntroducedAtPlans

example : overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨2,true,false⟩] 2 false =
  [⟨[0], true⟩, ⟨[0,1], true⟩] := by decide

example : overloadPlans [⟨0,true,false⟩, ⟨1,true,false⟩, ⟨2,true,false⟩, ⟨0,false,false⟩] 2 false =
  [⟨[0,3], true⟩, ⟨[0,1,3], true⟩] := by decide

example : overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨0,true,false⟩] 1 true =
  [⟨[0,1], false⟩, ⟨[0], false⟩] := by decide

example : overloadPlans [⟨1,true,true⟩] 1 false = [] := by decide

end ParserProofs.Tests.IntroducedAtPlans
end

section
namespace ParserProofs.Tests.IntroducedAtVersion

open ParserProofs.IntroducedAtVersion

example : compareVersions ("1rc1".toUTF8.data.toList) ("1cr1".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("1a".toUTF8.data.toList) ("1alpha".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("1.0".toUTF8.data.toList) ("1.0.0".toUTF8.data.toList) = 0 := by decide +kernel
example : compareVersions ("0000000000000000000000000000000000000002".toUTF8.data.toList) ("10".toUTF8.data.toList) = -1 := by decide +kernel
example : compareVersions ("1rc1".toUTF8.data.toList) ("1ga".toUTF8.data.toList) = -1 := by decide +kernel
example : compareVersions ("1zz".toUTF8.data.toList) ("1".toUTF8.data.toList) = -1 := by decide +kernel

end ParserProofs.Tests.IntroducedAtVersion
end

end

section

/-! ## XMLEntity -/

namespace ParserProofs.Tests.XMLEntity

open ParserProofs.XMLEntity

private def inputOf (scalars : List Nat) : ScalarInput :=
  ⟨scalars.length, fun index => scalars.getD index 0⟩

private def bytes (text : String) : List Nat :=
  text.toList.map Char.toNat

private def decode (text : String) : EntityPlan :=
  decodeEntityAt (inputOf (bytes text)) 0

example : decode "&amp;" = ⟨.success, 0x26, 5⟩ := by decide
example : decodeEntityAt (inputOf (bytes "xx&amp;")) 2 = ⟨.success, 0x26, 7⟩ := by decide
example : decode "&lt;" = ⟨.success, 0x3C, 4⟩ := by decide
example : decode "&gt;" = ⟨.success, 0x3E, 4⟩ := by decide
example : decode "&quot;" = ⟨.success, 0x22, 6⟩ := by decide
example : decode "&apos;" = ⟨.success, 0x27, 6⟩ := by decide

example : decode "&#65;" = ⟨.success, 65, 5⟩ := by decide
example : decode "&#+65;" = ⟨.success, 65, 6⟩ := by decide
example : decode "&#x41;" = ⟨.success, 65, 6⟩ := by decide
example : decode "&#x+1F600;" = ⟨.success, 0x1F600, 10⟩ := by decide
example : decode "&#128512;" = ⟨.success, 0x1F600, 9⟩ := by decide
example : decode "&#x10FFFF;" = ⟨.success, 0x10FFFF, 10⟩ := by decide
example : decode "&#0;" = ⟨.success, 0, 4⟩ := by decide

example : decode "&#xD800;" = ⟨.unknownEntity, 0, 8⟩ := by decide
example : decode "&#55296;" = ⟨.unknownEntity, 0, 8⟩ := by decide
example : decode "&#x110000;" = ⟨.unknownEntity, 0, 10⟩ := by decide
example : decode "&#4294967296;" = ⟨.unknownEntity, 0, 13⟩ := by decide
example : decode "&nope;" = ⟨.unknownEntity, 0, 6⟩ := by decide
example : decode "&#X41;" = ⟨.unknownEntity, 0, 6⟩ := by decide

example : decode "&amp" = ⟨.missingSemicolon, 0, 4⟩ := by decide
example : decode "&abcdefghijkl;" = ⟨.unknownEntity, 0, 14⟩ := by decide
example : decode "&abcdefghijklm;" = ⟨.missingSemicolon, 0, 13⟩ := by decide
example : decode "x" = ⟨.notEntity, 0, 0⟩ := by decide

theorem decode_supplementary_plane_instance :
    decode "&#x1F600;" = ⟨.success, 0x1F600, 9⟩ := by
  decide

end ParserProofs.Tests.XMLEntity

end

section

/-! ## CollectionFallbackElementWire -/

namespace ParserProofs.Tests.CollectionFallbackElementWire

open ParserProofs.Runtime.CollectionFallbackElementFFI

private def missing : UInt64 := 0xffffffffffffffff

#guard (run ⟨#[42, missing]⟩).count == 0
#guard (run ⟨#[42, missing, 1, 2]⟩).count == 0
#guard (run ⟨#[42, missing, 0]⟩).first == 42
#guard (run ⟨#[42, 5, 0]⟩).first == 5
#guard (run ⟨#[42, missing, 1, 2, 1, 2, 5, 9, missing]⟩).count == 2
#guard (run ⟨#[42, missing, 1, 2, 1, 2, 5, 9, missing]⟩).second == 9

end ParserProofs.Tests.CollectionFallbackElementWire

end

section

/-! ## JsExportDeclarationPlan -/

namespace ParserProofs.Tests.JsExportDeclarationPlan

open ParserProofs.JsExportDeclarationPlan

example : declarationCheck .classLike (.declaration true true false) = some .members := rfl
example : declarationCheck .classLike (.member .publicMember) = none := rfl
example : declarationCheck .constructor (.member .publicMember) = some .constructorParameters := rfl
example : declarationCheck .other (.declaration true true true) = none := rfl
example : declarationCheck .property (.member .publicMember) = some .property := rfl

example : (Runtime.JsExportDeclarationPlan.run ⟨.function, false, .privateMember, true, true, false⟩).check = some .function := by decide
example : (Runtime.JsExportDeclarationPlan.run ⟨.constructor, true, .publicMember, false, false, false⟩).check = some .constructorParameters := by decide
example : (Runtime.JsExportDeclarationPlan.run ⟨.property, true, .privateMember, false, false, false⟩).check = none := by decide

example :
    let plan := Runtime.JsExportFunctionChecks.run ⟨true⟩
    (plan.first, plan.second, plan.third) = (some .suspendDiagnostic, some .parameters, some .returnType) := by decide

example :
    let plan := Runtime.JsExportFunctionChecks.run ⟨false⟩
    (plan.first, plan.second, plan.third) = (some .parameters, some .returnType, none) := by decide

end ParserProofs.Tests.JsExportDeclarationPlan

end
