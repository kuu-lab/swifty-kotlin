import ParserProofs.AnnotationRetention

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
