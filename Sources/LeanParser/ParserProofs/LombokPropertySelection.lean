set_option warningAsError true

namespace ParserProofs.LombokPropertySelection

structure PropertyInput where
  name : List UInt8
  includeAnnotated : Bool
  excludeAnnotated : Bool
  valid : Bool
  deriving Repr, BEq

structure PlanInput where
  properties : List PropertyInput
  ofNames : List (List UInt8)
  excludedNames : List (List UInt8)
  onlyExplicitlyIncluded : Bool
  deriving Repr

def readU64 (bytes : List UInt8) (pos : Nat) : Nat :=
  (List.range 8).foldl (fun acc index =>
    acc + (bytes.getD (pos + index) 0).toNat * 256 ^ index) 0

def readU64At (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 > bytes.length then none else some (readU64 bytes pos, pos + 8)

def readFrame (bytes : List UInt8) (pos : Nat) : Option (List UInt8 × Nat) :=
  match readU64At bytes pos with
  | none => none
  | some (length, start) =>
    if length <= bytes.length - start then
      some ((bytes.drop start).take length, start + length)
    else
      none

def parsePropertiesLoop (bytes : List UInt8) (pos remaining : Nat) (acc : List PropertyInput) : Nat → Option (List PropertyInput × Nat)
  | 0 => none
  | fuel + 1 =>
    if remaining == 0 then
      some (acc, pos)
    else
      match readFrame bytes pos with
      | none => none
      | some (name, afterName) =>
        if afterName + 3 > bytes.length then
          none
        else
          parsePropertiesLoop bytes (afterName + 3) (remaining - 1) (acc ++ [{
            name := name
            includeAnnotated := bytes.getD afterName 0 != 0
            excludeAnnotated := bytes.getD (afterName + 1) 0 != 0
            valid := bytes.getD (afterName + 2) 0 != 0
          }]) fuel

def parseNamesLoop (bytes : List UInt8) (pos remaining : Nat) (acc : List (List UInt8)) : Nat → Option (List (List UInt8) × Nat)
  | 0 => none
  | fuel + 1 =>
    if remaining == 0 then
      some (acc, pos)
    else
      match readFrame bytes pos with
      | none => none
      | some (name, next) => parseNamesLoop bytes next (remaining - 1) (acc ++ [name]) fuel

def parseNames (bytes : List UInt8) (pos : Nat) : Option (List (List UInt8) × Nat) :=
  match readU64At bytes pos with
  | none => none
  | some (count, start) => parseNamesLoop bytes start count [] (count + 1)

def parseInput (bytes : List UInt8) : Option PlanInput :=
  match readU64At bytes 0 with
  | none => none
  | some (propertyCount, afterCount) =>
    match parsePropertiesLoop bytes afterCount propertyCount [] (propertyCount + 1) with
    | none => none
    | some (properties, afterProperties) =>
      match parseNames bytes afterProperties with
      | none => none
      | some (ofNames, afterOf) =>
        match parseNames bytes afterOf with
        | none => none
        | some (excludedNames, afterExcluded) =>
          if afterExcluded + 1 == bytes.length then
            some {
              properties := properties
              ofNames := ofNames
              excludedNames := excludedNames
              onlyExplicitlyIncluded := bytes.getD afterExcluded 0 != 0
            }
          else
            none

def containsName (names : List (List UInt8)) (name : List UInt8) : Bool :=
  names.any (· == name)

def selectIndexes (input : PlanInput) : List Nat :=
  (input.properties.zipIdx.filterMap fun pair =>
    let property := pair.1
    let index := pair.2
    if !property.valid then
      none
    else if input.ofNames != [] then
      if containsName input.ofNames property.name then some index else none
    else if containsName input.excludedNames property.name || property.excludeAnnotated then
      none
    else if input.onlyExplicitlyIncluded then
      if property.includeAnnotated then some index else none
    else
      some index)

def plan (bytes : List UInt8) : List Nat :=
  match parseInput bytes with
  | none => [0]
  | some input => [1, selectIndexes input |>.length] ++ selectIndexes input

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def fixture : PlanInput := {
  properties := [
    { name := asciiBytes "first", includeAnnotated := false, excludeAnnotated := true, valid := true },
    { name := asciiBytes "second", includeAnnotated := false, excludeAnnotated := false, valid := true },
    { name := asciiBytes "third", includeAnnotated := true, excludeAnnotated := false, valid := true }
  ]
  ofNames := []
  excludedNames := []
  onlyExplicitlyIncluded := false
}

theorem exclusion_annotation_and_order_instance :
    selectIndexes fixture = [1, 2] := by native_decide

theorem of_names_have_priority_over_exclusions_instance :
    selectIndexes { fixture with
      ofNames := [asciiBytes "first", asciiBytes "second"]
      excludedNames := [asciiBytes "first", asciiBytes "second"]
      onlyExplicitlyIncluded := true
    } = [0, 1] := by native_decide

theorem only_explicitly_included_requires_include_annotation_instance :
    selectIndexes { fixture with onlyExplicitlyIncluded := true } = [2] := by native_decide

theorem invalid_properties_are_not_selected_instance :
    selectIndexes { fixture with
      properties := fixture.properties ++ [{ name := asciiBytes "missing", includeAnnotated := true, excludeAnnotated := false, valid := false }]
    } = [1, 2] := by native_decide

end ParserProofs.LombokPropertySelection
