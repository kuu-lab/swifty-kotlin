import ParserProofs.UnicodeCaseMapping

set_option warningAsError true

namespace ParserProofs.LombokAccessorNames

open ParserProofs.UnicodeCaseMapping

structure AccessorInput where
  propertyName : String
  prefixes : List String
  isBoolean : Bool
  fluent : Bool
  noIsPrefix : Bool
  deriving Repr

def upperFirst (text : String) : String :=
  match text.toList with
  | [] => text
  | first :: rest => String.ofList (upperScalars first ++ rest)

def lowerFirst (text : String) : String :=
  match text.toList with
  | [] => text
  | first :: rest => String.ofList (lowerScalars first ++ rest)

def startsWithChars (pfx value : List Char) : Bool :=
  pfx.length <= value.length && value.take pfx.length == pfx

def dropUnderscores : List Char → List Char
  | '_' :: rest => dropUnderscores rest
  | chars => chars

def stripMatchingPrefix (name pfx : List Char) : Option String :=
  if pfx == [] || !startsWithChars pfx name then
    none
  else
    let remainder := name.drop pfx.length
    match remainder with
    | [] => none
    | first :: _ =>
      if isUpperScalar first || pfx.reverse.head? == some '_' || first == '_' then
        let cleaned := dropUnderscores remainder
        if cleaned == [] then none else some (lowerFirst (String.ofList cleaned))
      else
        none

def stripPrefixes (name : String) (prefixes : List String) : String :=
  match prefixes with
  | [] => name
  | pfx :: rest =>
    match stripMatchingPrefix name.toList pfx.toList with
    | some stripped => stripped
    | none => stripPrefixes name rest

def hasBooleanIsPrefix (baseName : String) : Bool :=
  match baseName.toList with
  | 'i' :: 's' :: first :: _ => isUpperScalar first
  | _ => false

def makeGetterName (baseName : String) (isBoolean fluent noIsPrefix : Bool) : String :=
  if fluent then
    baseName
  else if isBoolean && !noIsPrefix then
    if hasBooleanIsPrefix baseName then baseName else String.ofList ("is".toList ++ (upperFirst baseName).toList)
  else
    String.ofList ("get".toList ++ (upperFirst baseName).toList)

def makeSetterName (baseName : String) (fluent : Bool) : String :=
  if fluent then baseName else String.ofList ("set".toList ++ (upperFirst baseName).toList)

def accessorNames (input : AccessorInput) : String × String :=
  let baseName := stripPrefixes input.propertyName input.prefixes
  (makeGetterName baseName input.isBoolean input.fluent input.noIsPrefix,
   makeSetterName baseName input.fluent)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    let value := ((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (value, pos + 8)
  else
    none

def byteArrayOf (bytes : List UInt8) : ByteArray :=
  ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.length then
      match stringOfBytes ((bytes.drop afterLength).take count) with
      | some text => some (text, afterLength + count)
      | none => none
    else
      none

def readPrefixes (bytes : List UInt8) (pos : Nat) : Nat → Option (List String × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readString bytes pos with
    | none => none
    | some (pfx, next) =>
      match readPrefixes bytes next count with
      | none => none
      | some (prefixes, finish) => some (pfx :: prefixes, finish)

def readBool (bytes : List UInt8) (pos : Nat) : Option (Bool × Nat) :=
  if pos < bytes.length then some (bytes.getD pos 0 != 0, pos + 1) else none

def parseInput (bytes : List UInt8) : Option AccessorInput :=
  match readString bytes 0 with
  | none => none
  | some (propertyName, afterName) =>
    match readU64 bytes afterName with
    | none => none
    | some (prefixCount, afterCount) =>
      match readPrefixes bytes afterCount prefixCount with
      | none => none
      | some (prefixes, afterPrefixes) =>
        match readBool bytes afterPrefixes with
        | none => none
        | some (isBoolean, afterBoolean) =>
          match readBool bytes afterBoolean with
          | none => none
          | some (fluent, afterFluent) =>
            match readBool bytes afterFluent with
            | none => none
            | some (noIsPrefix, finish) =>
              if finish == bytes.length then
                some ⟨propertyName, prefixes, isBoolean, fluent, noIsPrefix⟩
              else
                none

theorem overlapping_prefixes_use_first_success_instance :
    stripPrefixes "abCDef" ["ab", "abC"] = "cDef" ∧
    stripPrefixes "abCDef" ["abC", "ab"] = "def" := by native_decide

theorem underscore_prefix_and_remainder_are_cleaned_instance :
    stripPrefixes "m__Enabled" ["m_"] = "enabled" ∧
    stripPrefixes "m__Enabled" ["m"] = "enabled" := by native_decide

theorem boolean_existing_is_upper_is_not_doubled_instance :
    makeGetterName "isReady" true false false = "isReady" ∧
    makeGetterName "island" true false false = "isIsland" ∧
    makeGetterName "isReady" true false true = "getIsReady" := by native_decide

theorem fluent_preserves_base_name_instance :
    makeGetterName "m_enabled" false true false = "m_enabled" ∧
    makeSetterName "m_enabled" true = "m_enabled" := by native_decide

theorem non_ascii_case_boundary_instance :
    makeGetterName "éclair" false false false = "getÉclair" ∧
    makeSetterName "éclair" false = "setÉclair" ∧
    stripPrefixes "xÉtat" ["x"] = "état" := by native_decide

theorem unicode_expansion_and_script_case_boundary_instance :
    upperFirst "œuvre" = "Œuvre" ∧
    upperFirst "ßpath" = "SSpath" ∧
    upperFirst "σίσυφος" = "Σίσυφος" := by native_decide

end ParserProofs.LombokAccessorNames

namespace ParserProofs.LombokConfig

structure Config where
  accessorsFluent : Bool
  accessorsChain : Bool
  accessorsPrefix : List String
  getterNoIsPrefix : Bool
  toStringIncludeFieldNames : Bool
  toStringOnlyExplicitlyIncluded : Bool
  equalsOnlyExplicitlyIncluded : Bool
  builderClassName : String
  logFieldName : String
  logFieldIsStatic : Bool
  deriving Repr

def defaultConfig : Config :=
  ⟨false, false, [], false, true, false, false, "*Builder", "log", true⟩

def trimLeft : List Char → List Char
  | ' ' :: rest => trimLeft rest
  | '\t' :: rest => trimLeft rest
  | '\r' :: rest => trimLeft rest
  | chars => chars

def trimRight (chars : List Char) : List Char :=
  (trimLeft chars.reverse).reverse

def trim (text : String) : String :=
  String.ofList (trimRight (trimLeft text.toList))

def lowerAscii (char : Char) : Char :=
  let n := char.toNat
  if 65 <= n && n <= 90 then Char.ofNat (n + 32) else char

def parseBool (text : String) : Option Bool :=
  let lowered := (trim text).toList.map lowerAscii
  if lowered == "true".toList then some true
  else if lowered == "false".toList then some false
  else none

def boolValue (text : String) (current : Bool) : Bool :=
  (parseBool text).getD current

def splitPlusEq : List Char → Option (List Char × List Char)
  | [] => none
  | '+' :: '=' :: rest => some ([], rest)
  | char :: rest =>
    match splitPlusEq rest with
    | none => none
    | some (before, after) => some (char :: before, after)

def splitEq : List Char → Option (List Char × List Char)
  | [] => none
  | '=' :: rest => some ([], rest)
  | char :: rest =>
    match splitEq rest with
    | none => none
    | some (before, after) => some (char :: before, after)

def applyAssignment (config : Config) (keyText valueText : String) : Config :=
  let key := trim keyText
  let value := trim valueText
  if key == "lombok.accessors.fluent" then
    { config with accessorsFluent := boolValue value config.accessorsFluent }
  else if key == "lombok.accessors.chain" then
    { config with accessorsChain := boolValue value config.accessorsChain }
  else if key == "lombok.accessors.prefix" then
    { config with accessorsPrefix := if value == "" then [] else [value] }
  else if key == "lombok.getter.noIsPrefix" then
    { config with getterNoIsPrefix := boolValue value config.getterNoIsPrefix }
  else if key == "lombok.toString.includeFieldNames" then
    { config with toStringIncludeFieldNames := boolValue value config.toStringIncludeFieldNames }
  else if key == "lombok.toString.onlyExplicitlyIncluded" then
    { config with toStringOnlyExplicitlyIncluded := boolValue value config.toStringOnlyExplicitlyIncluded }
  else if key == "lombok.equalsAndHashCode.onlyExplicitlyIncluded" then
    { config with equalsOnlyExplicitlyIncluded := boolValue value config.equalsOnlyExplicitlyIncluded }
  else if key == "lombok.builder.className" then
    { config with builderClassName := if value == "" then config.builderClassName else value }
  else if key == "lombok.log.fieldName" then
    { config with logFieldName := if value == "" then config.logFieldName else value }
  else if key == "lombok.log.fieldIsStatic" then
    { config with logFieldIsStatic := boolValue value config.logFieldIsStatic }
  else
    config

def applyLine (config : Config) (rawLine : String) : Config :=
  let line := trim rawLine
  if line == "" || line.toList.head? == some '#' then
    config
  else
    match splitPlusEq line.toList with
    | some (keyChars, valueChars) =>
      let key := trim (String.ofList keyChars)
      let value := trim (String.ofList valueChars)
      if key == "lombok.accessors.prefix" && value != "" then
        { config with accessorsPrefix := config.accessorsPrefix ++ [value] }
      else
        config
    | none =>
      match splitEq line.toList with
      | some (keyChars, valueChars) => applyAssignment config (String.ofList keyChars) (String.ofList valueChars)
      | none => config

def applyLines (config : Config) (lines : List String) : Config :=
  lines.foldl applyLine config

def evaluate (files : List (List String)) : Config :=
  files.foldl applyLines defaultConfig

theorem prefix_replacement_then_append_instance :
    (evaluate [[
      "lombok.accessors.prefix += m_",
      "lombok.accessors.prefix =",
      "lombok.accessors.prefix += x"
    ]]).accessorsPrefix = ["x"] := by native_decide

theorem ordered_files_and_invalid_values_preserve_existing_instance :
    let config := evaluate [
      ["lombok.accessors.prefix += m_", "lombok.accessors.fluent = true"],
      ["unknown.key = ignored", "lombok.accessors.fluent = invalid", "lombok.accessors.prefix += f"]
    ]
    config.accessorsPrefix = ["m_", "f"] ∧ config.accessorsFluent = true := by native_decide

theorem comments_empty_lines_and_scalar_values_instance :
    let config := evaluate [[
      "",
      "  # comment",
      "lombok.getter.noIsPrefix = TRUE",
      "lombok.builder.className = Builder2",
      "lombok.log.fieldIsStatic = false"
    ]]
    config.getterNoIsPrefix = true ∧
    config.builderClassName = "Builder2" ∧
    config.logFieldIsStatic = false := by native_decide

end ParserProofs.LombokConfig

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
