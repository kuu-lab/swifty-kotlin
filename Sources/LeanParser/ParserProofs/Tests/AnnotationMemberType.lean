import ParserProofs.AnnotationMemberType

namespace ParserProofs.Tests.AnnotationMemberType

open ParserProofs.AnnotationMemberType

private def utf8 (text : String) : List UInt8 := text.toUTF8.toList
private def u16le (value : Nat) : List UInt8 :=
  [UInt8.ofNat (value % 256), UInt8.ofNat (value / 256)]
private def encodeNode (node : TypeNode) : List UInt8 :=
  [UInt8.ofNat node.kind, UInt8.ofNat node.nullability, UInt8.ofNat node.projection]
    ++ u16le node.parent ++ u16le node.fqOffset ++ u16le node.fqLength

private def enumText := "sample.Direction"
private def arrayText := "kotlin.Array"
private def enumFq := utf8 enumText
private def arrayFq := utf8 arrayText
private def enumNode : TypeNode := ⟨3, 0, 1, 0, arrayFq.length, enumFq.length⟩
private def arrayNode : TypeNode := ⟨5, 0, 0, noParent, 0, arrayFq.length⟩
private def arrayEnumStrings := arrayFq ++ enumFq
private def shiftedArrayNode : TypeNode := ⟨5, 0, 0, noParent, 2 * fixedWidth, arrayFq.length⟩
private def shiftedEnumNode : TypeNode := ⟨3, 0, 1, 0, 2 * fixedWidth + arrayFq.length, enumFq.length⟩
private def arrayEnumBytes := encodeNode shiftedArrayNode ++ encodeNode shiftedEnumNode ++ arrayEnumStrings

example : directChildren [arrayNode, enumNode] 0 = [(1, enumNode)] := by native_decide
example : validNode arrayEnumStrings [arrayNode, enumNode] 0 3 = true := by native_decide
example : isLegal arrayEnumBytes 2 = true := by native_decide
example : validNode arrayEnumStrings [arrayNode, ⟨3, 1, 1, 0, arrayFq.length, enumFq.length⟩] 0 3 = false := by native_decide
example : validNode arrayEnumStrings [arrayNode, ⟨3, 0, 2, 0, arrayFq.length, enumFq.length⟩] 0 3 = false := by native_decide
example : validNode (utf8 "sample.Array") [⟨5, 0, 0, noParent, 0, (utf8 "sample.Array").length⟩] 0 2 = false := by native_decide
example : validNode (utf8 "kotlin.IntArray") [⟨5, 0, 0, noParent, 0, (utf8 "kotlin.IntArray").length⟩] 0 2 = true := by native_decide
example : validNode [] [⟨0, 1, 0, noParent, 0, 0⟩] 0 2 = false := by native_decide
example : validNode [] [⟨0, 0, 0, noParent, 0, 0⟩] 0 2 = true := by native_decide

end ParserProofs.Tests.AnnotationMemberType
