import Std.Data.HashSet

namespace ParserProofs.KClassSupertypes

inductive Kind where
  | enumClass
  | annotationClass
  | interface
  | other

structure Entry where
  display : String
  key : String
  enumPrefixCandidate : String
  isClass : Bool

private def anyName : String := "kotlin.Any"
private def enumName : String := "kotlin.Enum"

private def uniqueEntries (entries : List Entry) : List Entry := Id.run do
  let mut seen : Std.HashSet String := {}
  let mut unique := #[]
  for entry in entries do
    if !entry.display.isEmpty && !seen.contains entry.key then
      seen := seen.insert entry.key
      unique := unique.push entry
  return unique.toList

def displayNames (kind : Kind) (qualifiedName simpleName : String)
    (declared : List Entry) : List String :=
  if qualifiedName == anyName then
    []
  else
    let entries := uniqueEntries declared
    let nonAny := entries.filter (·.key != anyName)
    let names := nonAny.map Entry.display
    match kind with
    | .enumClass =>
      let names := if entries.any (·.enumPrefixCandidate == enumName) then names
        else
          let arg := if qualifiedName.isEmpty then simpleName else qualifiedName
          (enumName ++ "<" ++ arg ++ ">") :: names
      if entries.any (·.key == anyName) then names ++ [anyName] else names
    | .annotationClass => ["kotlin.Annotation", anyName]
    | .interface => names ++ [anyName]
    | .other => if nonAny.any Entry.isClass then names else names ++ [anyName]

def joined (kind : Kind) (qualifiedName simpleName : String) (declared : List Entry) : String :=
  String.intercalate "|" (displayNames kind qualifiedName simpleName declared)

end ParserProofs.KClassSupertypes
