import ParserProofs.JsExportableType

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

example : isExportable nestedArrayBytes 3 2 = true := by native_decide
example : evaluateNodes [0, 1] [] [⟨kindUnit, 0, 0, 0⟩, ⟨kindString, 0, 0, 0⟩, ⟨kindFunction, 0, 0, 2⟩] =
    [false, true, false] := by native_decide
example : evaluateNodes [0] [] [⟨kindCycle, 0, 0, 0⟩, ⟨kindExportedClass, 0, 0, 1⟩] = [true, true] := by native_decide
example : evaluateNodes [0] [] [⟨18, 0, 0, 0⟩, ⟨kindKotlinArray, 0, 0, 1⟩] = [false, false] := by native_decide
example : isExportable nestedArrayBytes 3 1 = false := by native_decide

end ParserProofs.Tests.JsExportableType
