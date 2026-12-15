import ParserProofs.Annotation

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
private def enumNode : TypeNode := ⟨annotationMemberTypeNodeKindEnumClass, nullabilityNonNull, 1, 0, arrayFq.length, enumFq.length⟩
private def arrayNode : TypeNode := ⟨annotationMemberTypeNodeKindClass, nullabilityNonNull, 0, noParent, 0, arrayFq.length⟩
private def arrayEnumStrings := arrayFq ++ enumFq
private def shiftedArrayNode : TypeNode := ⟨annotationMemberTypeNodeKindClass, nullabilityNonNull, 0, noParent, 2 * fixedWidth, arrayFq.length⟩
private def shiftedEnumNode : TypeNode := ⟨annotationMemberTypeNodeKindEnumClass, nullabilityNonNull, 1, 0, 2 * fixedWidth + arrayFq.length, enumFq.length⟩
private def arrayEnumBytes := encodeNode shiftedArrayNode ++ encodeNode shiftedEnumNode ++ arrayEnumStrings

example : directChildren [arrayNode, enumNode] 0 = [(1, enumNode)] := by decide +kernel
example : validNode arrayEnumStrings [arrayNode, enumNode] 0 3 = true := by decide +kernel
example : isLegal arrayEnumBytes 2 = true := by decide +kernel
example : validNode arrayEnumStrings [arrayNode, ⟨annotationMemberTypeNodeKindEnumClass, nullabilityNullable, 1, 0, arrayFq.length, enumFq.length⟩] 0 3 = false := by decide +kernel
example : validNode arrayEnumStrings [arrayNode, ⟨annotationMemberTypeNodeKindEnumClass, nullabilityNonNull, 2, 0, arrayFq.length, enumFq.length⟩] 0 3 = false := by decide +kernel
example : validNode (utf8 "sample.Array") [⟨annotationMemberTypeNodeKindClass, nullabilityNonNull, 0, noParent, 0, (utf8 "sample.Array").length⟩] 0 2 = false := by decide +kernel
example : validNode (utf8 "kotlin.IntArray") [⟨annotationMemberTypeNodeKindClass, nullabilityNonNull, 0, noParent, 0, (utf8 "kotlin.IntArray").length⟩] 0 2 = true := by decide +kernel
example : validNode [] [⟨annotationMemberTypeNodeKindPrimitive, nullabilityNullable, 0, noParent, 0, 0⟩] 0 2 = false := by decide
example : validNode [] [⟨annotationMemberTypeNodeKindPrimitive, nullabilityNonNull, 0, noParent, 0, 0⟩] 0 2 = true := by decide

end ParserProofs.Tests.AnnotationMemberType
end

section
namespace ParserProofs.Tests.AnnotationRetention

open ParserProofs.AnnotationRetention

private def words (text : String) : Spelling :=
  text.toList.map fun char => if char == ' ' then char.val ||| 0x400000 else char.val

private def importEntry (entry alias : String) : EntryImport :=
  ⟨words alias, ["kotlin", "annotation", "AnnotationRetention", entry].map words⟩

example : decide (words "value = (( SourceOnly ))")
    [importEntry "SOURCE" "SourceOnly"] =
      ⟨.runtime, 7, some "kotlin.annotation.AnnotationRetention.SOURCE"⟩ := by decide

example : decide (words "((AnnotationRetention.RUNTIME))")
    [importEntry "BINARY" "RUNTIME"] = ⟨.runtime, 0, none⟩ := by decide

example : decide (words "Flag")
    [importEntry "UNKNOWN" "Flag", importEntry "BINARY" "Flag"] =
      ⟨.runtime, 0, none⟩ := by decide

example : decide (words "(BINARY)(SOURCE)") [] = ⟨.runtime, 0, none⟩ := by decide

example : decide (words "==value= ((.AnnotationRetention..BINARY.))") [] =
    ⟨.binary, 1, none⟩ := by decide

end ParserProofs.Tests.AnnotationRetention
end

section
namespace ParserProofs.Tests.AnnotationSymbolResolution

open ParserProofs.AnnotationSymbolResolution

private def trace (qualified global : Bool) (hits : List Probe) : Option Nat × List Probe :=
  let search : Search (StateM (List Probe)) Nat := {
    packageDepth := 1
    ownerCount := 2
    importCount := 2
    qualified
    allowGlobalShortName := global
    ownerDepth := fun index => pure (if index == 0 then 3 else 2)
    importHeader := fun index => pure { matchesName := true, isWildcard := index == 0 }
    defaultImportCount := fun _ => pure 2
    lookup := fun probe => do
      let prior ← get
      set (prior ++ [probe])
      return if hits.contains probe then some prior.length else none
  }
  (resolve search).run []

example :
    trace false true [.lexical 0 2, .lexical 1 2, .samePackage] =
      (some 1, [.lexical 0 3, .lexical 0 2]) := by decide +kernel

example :
    trace true true [.absolute, .defaultImport 0, .globalShortName] =
      (some 6, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1,
        .samePackage, .qualifiedWildcardMember 0, .absolute]) := by decide +kernel

example :
    trace false true [.defaultImport 1, .globalShortName] =
      (some 10, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1, .samePackage,
        .explicitImport 0, .importedMember 0, .explicitImport 1, .importedMember 1,
        .defaultImport 0, .defaultImport 1]) := by decide +kernel

example :
    trace false false [.globalShortName] =
      (none, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1, .samePackage,
        .explicitImport 0, .importedMember 0, .explicitImport 1, .importedMember 1,
        .defaultImport 0, .defaultImport 1]) := by decide +kernel

end ParserProofs.Tests.AnnotationSymbolResolution
end
