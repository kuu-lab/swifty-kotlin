set_option warningAsError true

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
