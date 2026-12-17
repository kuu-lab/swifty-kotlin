import ParserProofs.Annotation

namespace ParserProofs.Tests.AnnotationMemberType

open ParserProofs.AnnotationMemberType
open ParserProofs.GeneratedEnumCodes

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
private def arrayEnumStrings := arrayFq ++ enumFq
private def shiftedArrayNode : TypeNode := ⟨annotationMemberTypeNodeKindClass, nullabilityNonNull, 0, noParent, 2 * fixedWidth, arrayFq.length⟩
private def shiftedEnumNode : TypeNode := ⟨annotationMemberTypeNodeKindEnumClass, nullabilityNonNull, 1, 0, 2 * fixedWidth + arrayFq.length, enumFq.length⟩
private def arrayEnumBytes := encodeNode shiftedArrayNode ++ encodeNode shiftedEnumNode ++ arrayEnumStrings

example : isLegal arrayEnumBytes 2 = true := by decide +kernel

end ParserProofs.Tests.AnnotationMemberType
