import ParserProofs.ReflectionMetadata

namespace ParserProofs.Tests.KClassSupertypes

open ParserProofs.KClassSupertypes

private def anyEntry : Entry := ⟨"kotlin.Any", "kotlin.Any", "kotlin.Any", true⟩
private def parent : Entry := ⟨"example.Parent", "example.Parent", "example.Par", true⟩
private def generic : Entry :=
  ⟨"example.Generic<kotlin.String>", "example.Generic<kotlin.String>", "example.Gen", false⟩

example (kind : Kind) (simpleName : String) (entries : List Entry) :
    displayNames kind "kotlin.Any" simpleName entries = [] := rfl

example : joined .annotationClass "example.Tag" "Tag" [parent] =
    "kotlin.Annotation|kotlin.Any" := by native_decide

example : joined .enumClass "" "Choice" [anyEntry, generic] =
    "kotlin.Enum<Choice>|example.Generic<kotlin.String>|kotlin.Any" := by native_decide

example :
    joined .enumClass "example.Choice" "Choice"
      [generic, ⟨"kotlin.Enum<example.Choice>", "kotlin.Enum<example.Choice>", "kotlin.Enum", true⟩] =
    "example.Generic<kotlin.String>|kotlin.Enum<example.Choice>" := by native_decide

example : joined .interface "example.Child" "Child" [anyEntry, generic, generic] =
    "example.Generic<kotlin.String>|kotlin.Any" := by native_decide

example : joined .other "example.Child" "Child" [anyEntry, parent, generic] =
    "example.Parent|example.Generic<kotlin.String>" := by native_decide

example : joined .other "example.Child" "Child" [⟨"", "", "", true⟩] =
    "kotlin.Any" := by native_decide

example :
    displayNames .other "example.Child" "Child"
      [⟨"é", "é", "", false⟩, ⟨"é", "é", "", true⟩] = ["é", "kotlin.Any"] := by native_decide

end ParserProofs.Tests.KClassSupertypes
