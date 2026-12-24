import ParserProofs.UnicodeCaseMapping

section

/- Original module: Lombok. -/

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
  bytes.toByteArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64 bytes pos
  if afterLength + count <= bytes.length then do
    let text ← stringOfBytes ((bytes.drop afterLength).take count)
    some (text, afterLength + count)
  else
    none

def readPrefixes (bytes : List UInt8) (pos : Nat) : Nat → Option (List String × Nat)
  | 0 => some ([], pos)
  | count + 1 => do
    let (pfx, next) ← readString bytes pos
    let (prefixes, finish) ← readPrefixes bytes next count
    some (pfx :: prefixes, finish)

def readBool (bytes : List UInt8) (pos : Nat) : Option (Bool × Nat) :=
  if pos < bytes.length then some (bytes.getD pos 0 != 0, pos + 1) else none

def parseInput (bytes : List UInt8) : Option AccessorInput := do
  let (propertyName, afterName) ← readString bytes 0
  let (prefixCount, afterCount) ← readU64 bytes afterName
  let (prefixes, afterPrefixes) ← readPrefixes bytes afterCount prefixCount
  let (isBoolean, afterBoolean) ← readBool bytes afterPrefixes
  let (fluent, afterFluent) ← readBool bytes afterBoolean
  let (noIsPrefix, finish) ← readBool bytes afterFluent
  if finish == bytes.length then
    some ⟨propertyName, prefixes, isBoolean, fluent, noIsPrefix⟩
  else
    none

theorem overlapping_prefixes_use_first_success
    (name pfx : String) (rest : List String) (stripped : String)
    (hMatch : stripMatchingPrefix name.toList pfx.toList = some stripped) :
    stripPrefixes name (pfx :: rest) = stripped := by
  simp [stripPrefixes, hMatch]

theorem stripPrefixes_skips_non_matching_head
    (name pfx : String) (rest : List String)
    (hNoMatch : stripMatchingPrefix name.toList pfx.toList = none) :
    stripPrefixes name (pfx :: rest) = stripPrefixes name rest := by
  simp [stripPrefixes, hNoMatch]

theorem underscore_prefix_and_remainder_are_cleaned (cs : List Char) :
    dropUnderscores ('_' :: cs) = dropUnderscores cs := rfl

theorem dropUnderscores_stops_at_non_underscore (c : Char) (cs : List Char) (hNe : c ≠ '_') :
    dropUnderscores (c :: cs) = c :: cs := by
  unfold dropUnderscores
  split
  · rename_i h
    exact absurd (List.cons.inj h).1 hNe
  · rfl

theorem boolean_existing_is_upper_is_not_doubled (baseName : String)
    (hIs : hasBooleanIsPrefix baseName = true) :
    makeGetterName baseName true false false = baseName := by
  simp [makeGetterName, hIs]

theorem boolean_without_is_prefix_gets_is (baseName : String)
    (hNotIs : hasBooleanIsPrefix baseName = false) :
    makeGetterName baseName true false false =
      String.ofList ("is".toList ++ (upperFirst baseName).toList) := by
  simp [makeGetterName, hNotIs]

theorem noIsPrefix_forces_get_prefix (baseName : String) (isBoolean : Bool) :
    makeGetterName baseName isBoolean false true =
      String.ofList ("get".toList ++ (upperFirst baseName).toList) := by
  simp [makeGetterName]

theorem fluent_preserves_base_name (baseName : String) (isBoolean noIsPrefix : Bool) :
    makeGetterName baseName isBoolean true noIsPrefix = baseName ∧
    makeSetterName baseName true = baseName := by
  simp [makeGetterName, makeSetterName]

theorem upperFirst_expands_first_scalar (first : Char) (rest : List Char) :
    upperFirst (String.ofList (first :: rest)) = String.ofList (upperScalars first ++ rest) := by
  simp [upperFirst]

theorem lowerFirst_expands_first_scalar (first : Char) (rest : List Char) :
    lowerFirst (String.ofList (first :: rest)) = String.ofList (lowerScalars first ++ rest) := by
  simp [lowerFirst]

theorem non_boolean_getter_and_setter_use_upperFirst (baseName : String) (noIsPrefix : Bool) :
    makeGetterName baseName false false noIsPrefix =
      String.ofList ("get".toList ++ (upperFirst baseName).toList) ∧
    makeSetterName baseName false =
      String.ofList ("set".toList ++ (upperFirst baseName).toList) := by
  simp [makeGetterName, makeSetterName]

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
  | char :: rest => do
    let (before, after) ← splitPlusEq rest
    some (char :: before, after)

def splitEq : List Char → Option (List Char × List Char)
  | [] => none
  | '=' :: rest => some ([], rest)
  | char :: rest => do
    let (before, after) ← splitEq rest
    some (char :: before, after)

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

theorem prefix_assignment_clears_on_empty (config : Config) :
    (applyAssignment config "lombok.accessors.prefix" "").accessorsPrefix = [] := by
  have hKey : trim "lombok.accessors.prefix" = "lombok.accessors.prefix" := by decide
  have hVal : trim "" = "" := rfl
  simp [applyAssignment, hKey, hVal]

theorem prefix_assignment_replaces_with_singleton (config : Config) (value : String)
    (hNonEmpty : trim value ≠ "") :
    (applyAssignment config "lombok.accessors.prefix" value).accessorsPrefix = [trim value] := by
  have hKey : trim "lombok.accessors.prefix" = "lombok.accessors.prefix" := by decide
  simp [applyAssignment, hKey, hNonEmpty]

theorem invalid_bool_preserves_existing (text : String) (current : Bool)
    (hNone : parseBool text = none) :
    boolValue text current = current := by
  simp [boolValue, hNone]

theorem evaluate_append_files (first second : List (List String)) :
    evaluate (first ++ second) = second.foldl applyLines (evaluate first) := by
  simp [evaluate, List.foldl_append]

theorem applyLines_append (config : Config) (first second : List String) :
    applyLines config (first ++ second) = applyLines (applyLines config first) second := by
  simp [applyLines, List.foldl_append]

theorem empty_line_preserves_config (config : Config) (rawLine : String)
    (hEmpty : trim rawLine = "") :
    applyLine config rawLine = config := by
  simp [applyLine, hEmpty]

theorem comment_line_preserves_config (config : Config) (rawLine : String)
    (hComment : (trim rawLine).toList.head? = some '#') :
    applyLine config rawLine = config := by
  simp [applyLine, hComment]

theorem builder_class_name_ignores_empty (config : Config) (value : String) :
    (applyAssignment config "lombok.builder.className" value).builderClassName =
      if trim value == "" then config.builderClassName else trim value := by
  have hKey : trim "lombok.builder.className" = "lombok.builder.className" := by decide
  simp [applyAssignment, hKey]

theorem log_field_static_updates_via_boolValue (config : Config) (value : String) :
    (applyAssignment config "lombok.log.fieldIsStatic" value).logFieldIsStatic =
      boolValue (trim value) config.logFieldIsStatic := by
  have hKey : trim "lombok.log.fieldIsStatic" = "lombok.log.fieldIsStatic" := by decide
  simp [applyAssignment, hKey]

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

def readFrame (bytes : List UInt8) (pos : Nat) : Option (List UInt8 × Nat) := do
  let (length, start) ← readU64At bytes pos
  if length <= bytes.length - start then
    some ((bytes.drop start).take length, start + length)
  else
    none

def parsePropertiesLoop (bytes : List UInt8) (pos remaining : Nat) (acc : List PropertyInput) : Nat → Option (List PropertyInput × Nat)
  | 0 => none
  | fuel + 1 =>
    if remaining == 0 then
      some (acc, pos)
    else do
      let (name, afterName) ← readFrame bytes pos
      if afterName + 3 > bytes.length then
        none
      else
        parsePropertiesLoop bytes (afterName + 3) (remaining - 1) (acc ++ [{
          name := name
          includeAnnotated := bytes.getD afterName 0 != 0
          excludeAnnotated := bytes.getD (afterName + 1) 0 != 0
          valid := bytes.getD (afterName + 2) 0 != 0
        }]) fuel

private def readU64PropsArr (arr : Array UInt8) (pos : Nat) : Nat :=
  (List.range 8).foldl (fun acc index =>
    acc + (arr.getD (pos + index) 0).toNat * 256 ^ index) 0

private def readU64AtPropsArr (arr : Array UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 > arr.size then none else some (readU64PropsArr arr pos, pos + 8)

private def readFramePropsArr (arr : Array UInt8) (pos : Nat) : Option (List UInt8 × Nat) := do
  let (length, start) ← readU64AtPropsArr arr pos
  if length <= arr.size - start then
    some ((arr.extract start (start + length)).toList, start + length)
  else
    none

private def parsePropertiesLoopFastGo (arr : Array UInt8) (pos remaining : Nat)
    (revAcc : List PropertyInput) : Nat → Option (List PropertyInput × Nat)
  | 0 => none
  | fuel + 1 =>
    if remaining == 0 then
      some (revAcc.reverse, pos)
    else do
      let (name, afterName) ← readFramePropsArr arr pos
      if afterName + 3 > arr.size then
        none
      else
        parsePropertiesLoopFastGo arr (afterName + 3) (remaining - 1) ({
          name := name
          includeAnnotated := arr.getD afterName 0 != 0
          excludeAnnotated := arr.getD (afterName + 1) 0 != 0
          valid := arr.getD (afterName + 2) 0 != 0
        } :: revAcc) fuel

private def parsePropertiesLoopFast (bytes : List UInt8) (pos remaining : Nat)
    (acc : List PropertyInput) (fuel : Nat) : Option (List PropertyInput × Nat) :=
  parsePropertiesLoopFastGo bytes.toArray pos remaining acc.reverse fuel

private theorem readU64AtPropsArr_eq (arr : Array UInt8) (pos : Nat) :
    readU64AtPropsArr arr pos = readU64At arr.toList pos := by
  simp [readU64AtPropsArr, readU64At, readU64PropsArr, readU64]

private theorem readFramePropsArr_eq (arr : Array UInt8) (pos : Nat) :
    readFramePropsArr arr pos = readFrame arr.toList pos := by
  unfold readFramePropsArr readFrame
  rw [readU64AtPropsArr_eq]
  cases readU64At arr.toList pos with
  | none => rfl
  | some p =>
    rcases p with ⟨length, start⟩
    simp [Array.toList_extract, List.take_drop]

private theorem parsePropertiesLoopFastGo_eq (arr : Array UInt8) (pos remaining : Nat)
    (revAcc : List PropertyInput) (fuel : Nat) :
    parsePropertiesLoopFastGo arr pos remaining revAcc fuel =
      parsePropertiesLoop arr.toList pos remaining revAcc.reverse fuel := by
  induction fuel generalizing pos remaining revAcc with
  | zero => rfl
  | succ fuel ih =>
    rw [parsePropertiesLoopFastGo, parsePropertiesLoop]
    by_cases hrem : (remaining == 0) = true
    · simp [hrem]
    · simp only [hrem, Bool.false_eq_true, ↓reduceIte]
      rw [readFramePropsArr_eq]
      cases readFrame arr.toList pos with
      | none => rfl
      | some p =>
        rcases p with ⟨name, afterName⟩
        simp only [Bind.bind, Option.bind, gt_iff_lt, Array.length_toList]
        split
        · rfl
        · simpa [List.reverse_cons] using ih (afterName + 3) (remaining - 1) ({
            name := name
            includeAnnotated := arr.getD afterName 0 != 0
            excludeAnnotated := arr.getD (afterName + 1) 0 != 0
            valid := arr.getD (afterName + 2) 0 != 0
          } :: revAcc)

@[csimp] private theorem parsePropertiesLoop_eq_fast :
    @parsePropertiesLoop = @parsePropertiesLoopFast := by
  funext bytes pos remaining acc fuel
  symm
  simpa [parsePropertiesLoopFast] using
    parsePropertiesLoopFastGo_eq bytes.toArray pos remaining acc.reverse fuel

def parseNamesLoop (bytes : List UInt8) (pos remaining : Nat) (acc : List (List UInt8)) : Nat → Option (List (List UInt8) × Nat)
  | 0 => none
  | fuel + 1 =>
    if remaining == 0 then
      some (acc, pos)
    else do
      let (name, next) ← readFrame bytes pos
      parseNamesLoop bytes next (remaining - 1) (acc ++ [name]) fuel

def parseNames (bytes : List UInt8) (pos : Nat) : Option (List (List UInt8) × Nat) := do
  let (count, start) ← readU64At bytes pos
  parseNamesLoop bytes start count [] (count + 1)

private def readU64Arr (arr : Array UInt8) (pos : Nat) : Nat :=
  (List.range 8).foldl (fun acc index =>
    acc + (arr.getD (pos + index) 0).toNat * 256 ^ index) 0

private def readU64AtArr (arr : Array UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 > arr.size then none else some (readU64Arr arr pos, pos + 8)

private def readFrameArr (arr : Array UInt8) (pos : Nat) : Option (List UInt8 × Nat) := do
  let (length, start) ← readU64AtArr arr pos
  if length <= arr.size - start then
    some ((arr.extract start (start + length)).toList, start + length)
  else
    none

private def parseNamesLoopFast (arr : Array UInt8) (pos remaining : Nat)
    (revAcc : List (List UInt8)) : Nat → Option (List (List UInt8) × Nat)
  | 0 => none
  | fuel + 1 =>
    if remaining == 0 then
      some (revAcc.reverse, pos)
    else do
      let (name, next) ← readFrameArr arr pos
      parseNamesLoopFast arr next (remaining - 1) (name :: revAcc) fuel

private def parseNamesFast (bytes : List UInt8) (pos : Nat) : Option (List (List UInt8) × Nat) := do
  let arr := bytes.toArray
  let (count, start) ← readU64AtArr arr pos
  parseNamesLoopFast arr start count [] (count + 1)

private theorem readU64AtArr_eq (arr : Array UInt8) (pos : Nat) :
    readU64AtArr arr pos = readU64At arr.toList pos := by
  simp [readU64AtArr, readU64At, readU64Arr, readU64]

private theorem readFrameArr_eq (arr : Array UInt8) (pos : Nat) :
    readFrameArr arr pos = readFrame arr.toList pos := by
  unfold readFrameArr readFrame
  rw [readU64AtArr_eq]
  cases readU64At arr.toList pos with
  | none => rfl
  | some p =>
    rcases p with ⟨length, start⟩
    simp [Array.toList_extract, List.take_drop]

private theorem parseNamesLoopFast_eq (arr : Array UInt8) (pos remaining : Nat)
    (revAcc : List (List UInt8)) (fuel : Nat) :
    parseNamesLoopFast arr pos remaining revAcc fuel =
      (parseNamesLoop arr.toList pos remaining revAcc.reverse fuel) := by
  induction fuel generalizing pos remaining revAcc with
  | zero => rfl
  | succ fuel ih =>
    rw [parseNamesLoopFast, parseNamesLoop]
    by_cases hrem : (remaining == 0) = true
    · simp [hrem]
    · simp only [hrem, Bool.false_eq_true, ↓reduceIte]
      rw [readFrameArr_eq]
      cases readFrame arr.toList pos with
      | none => rfl
      | some p =>
        rcases p with ⟨name, next⟩
        simpa [List.reverse_cons] using ih next (remaining - 1) (name :: revAcc)

@[csimp] private theorem parseNames_eq_fast : @parseNames = @parseNamesFast := by
  funext bytes pos
  symm
  unfold parseNamesFast parseNames
  have h := readU64AtArr_eq bytes.toArray pos
  rw [List.toList_toArray] at h
  simp only [Bind.bind, Option.bind]
  rw [h]
  cases readU64At bytes pos with
  | none => rfl
  | some p =>
    rcases p with ⟨count, start⟩
    simpa [List.toList_toArray] using parseNamesLoopFast_eq bytes.toArray start count [] (count + 1)

def parseInput (bytes : List UInt8) : Option PlanInput := do
  let (propertyCount, afterCount) ← readU64At bytes 0
  let (properties, afterProperties) ← parsePropertiesLoop bytes afterCount propertyCount [] (propertyCount + 1)
  let (ofNames, afterOf) ← parseNames bytes afterProperties
  let (excludedNames, afterExcluded) ← parseNames bytes afterOf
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
  names.contains name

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

private theorem mem_selectIndexes_iff (input : PlanInput) (idx : Nat) :
    idx ∈ selectIndexes input ↔
      ∃ prop, (prop, idx) ∈ input.properties.zipIdx ∧
        prop.valid = true ∧
        (if input.ofNames != [] then
          containsName input.ofNames prop.name = true
        else
          containsName input.excludedNames prop.name = false ∧
          prop.excludeAnnotated = false ∧
          (input.onlyExplicitlyIncluded = true → prop.includeAnnotated = true)) := by
  unfold selectIndexes
  rw [List.mem_filterMap]
  constructor
  · rintro ⟨⟨prop, i⟩, hMem, hSome⟩
    cases hValid : prop.valid with
    | false => simp [hValid] at hSome
    | true =>
      cases hOf : (input.ofNames != []) with
      | true =>
        cases hInOf : containsName input.ofNames prop.name with
        | false => simp [hValid, hOf, hInOf] at hSome
        | true =>
          simp only [hValid, Bool.not_true, Bool.false_eq_true, ↓reduceIte, hOf, hInOf,
            Option.some.injEq] at hSome
          subst hSome
          exact ⟨prop, hMem, hValid, by simp [hInOf]⟩
      | false =>
        cases hExclName : containsName input.excludedNames prop.name with
        | true => simp [hValid, hOf, hExclName] at hSome
        | false =>
          cases hExclAnn : prop.excludeAnnotated with
          | true => simp [hValid, hOf, hExclName, hExclAnn] at hSome
          | false =>
            cases hOnly : input.onlyExplicitlyIncluded with
            | false =>
              simp only [hValid, Bool.not_true, Bool.false_eq_true, ↓reduceIte, hOf,
                hExclName, hExclAnn, Bool.or_self, hOnly, Option.some.injEq] at hSome
              subst hSome
              exact ⟨prop, hMem, hValid, by simp [hExclName, hExclAnn]⟩
            | true =>
              cases hInc : prop.includeAnnotated with
              | false => simp [hValid, hOf, hExclName, hExclAnn, hOnly, hInc] at hSome
              | true =>
                simp only [hValid, Bool.not_true, Bool.false_eq_true, ↓reduceIte, hOf,
                  hExclName, hExclAnn, Bool.or_self, hOnly, hInc, Option.some.injEq] at hSome
                subst hSome
                exact ⟨prop, hMem, hValid, by simp [hExclName, hExclAnn, hInc]⟩
  · rintro ⟨prop, hMem, hValid, hCond⟩
    refine ⟨(prop, idx), hMem, ?_⟩
    simp only [hValid, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
    cases hOf : (input.ofNames != []) with
    | true =>
      simp only [hOf, ↓reduceIte] at hCond ⊢
      simp [hCond]
    | false =>
      simp only [hOf, Bool.false_eq_true, ↓reduceIte] at hCond ⊢
      rcases hCond with ⟨hNotExclName, hNotExclAnn, hInc⟩
      simp only [hNotExclName, hNotExclAnn, Bool.or_self, Bool.false_eq_true, ↓reduceIte]
      cases hOnly : input.onlyExplicitlyIncluded with
      | false => rfl
      | true => simp [hInc hOnly]

private theorem zipIdx_unique_prop (props : List PropertyInput) (p1 p2 : PropertyInput) (idx : Nat)
    (h1 : (p1, idx) ∈ props.zipIdx) (h2 : (p2, idx) ∈ props.zipIdx) : p1 = p2 := by
  rcases List.mem_zipIdx h1 with ⟨_, _, hEq1⟩
  rcases List.mem_zipIdx h2 with ⟨_, _, hEq2⟩
  rw [hEq1, hEq2]

theorem exclusion_annotation_and_names_exclude
    (input : PlanInput) (prop : PropertyInput) (idx : Nat)
    (hAt : (prop, idx) ∈ input.properties.zipIdx)
    (hNoOf : input.ofNames = [])
    (hExcl : containsName input.excludedNames prop.name = true ∨ prop.excludeAnnotated = true) :
    idx ∉ selectIndexes input := by
  intro hIn
  rcases (mem_selectIndexes_iff input idx).mp hIn with ⟨prop', hAt', _, hCond⟩
  have hEq := zipIdx_unique_prop input.properties prop prop' idx hAt hAt'
  subst hEq
  simp only [hNoOf, bne_self_eq_false, Bool.false_eq_true, ↓reduceIte] at hCond
  rcases hExcl with h | h
  · rw [h] at hCond; simp at hCond
  · rw [h] at hCond; simp at hCond

theorem of_names_have_priority_over_exclusions
    (input : PlanInput) (prop : PropertyInput) (idx : Nat)
    (hAt : (prop, idx) ∈ input.properties.zipIdx)
    (hValid : prop.valid = true)
    (hOfNonEmpty : input.ofNames ≠ [])
    (hInOf : containsName input.ofNames prop.name = true) :
    idx ∈ selectIndexes input := by
  rw [mem_selectIndexes_iff]
  exact ⟨prop, hAt, hValid, by simp [hOfNonEmpty, hInOf]⟩

theorem only_explicitly_included_requires_include_annotation
    (input : PlanInput) (prop : PropertyInput) (idx : Nat)
    (hAt : (prop, idx) ∈ input.properties.zipIdx)
    (hNoOf : input.ofNames = [])
    (hOnly : input.onlyExplicitlyIncluded = true)
    (hNotInc : prop.includeAnnotated = false) :
    idx ∉ selectIndexes input := by
  intro hIn
  rcases (mem_selectIndexes_iff input idx).mp hIn with ⟨prop', hAt', _, hCond⟩
  have hEq := zipIdx_unique_prop input.properties prop prop' idx hAt hAt'
  subst hEq
  simp [hNoOf, hOnly, hNotInc] at hCond

theorem invalid_properties_are_not_selected
    (input : PlanInput) (prop : PropertyInput) (idx : Nat)
    (hAt : (prop, idx) ∈ input.properties.zipIdx)
    (hInvalid : prop.valid = false) :
    idx ∉ selectIndexes input := by
  intro hIn
  rcases (mem_selectIndexes_iff input idx).mp hIn with ⟨prop', hAt', hValid, _⟩
  have hEq := zipIdx_unique_prop input.properties prop prop' idx hAt hAt'
  subst hEq
  rw [hInvalid] at hValid
  contradiction

end ParserProofs.LombokPropertySelection

end

section

/- Original module: LombokSignatureSelection. -/

namespace ParserProofs.LombokSignatureSelection

inductive Kind where
  | other | constructor | function | class | enumClass
  deriving DecidableEq

def Kind.fromCode : UInt64 → Kind
  | 1 => .constructor
  | 2 => .function
  | 3 => .class
  | 4 => .enumClass
  | _ => .other

structure Callable where
  kind : Kind
  owner : Option UInt64
  arity : Option UInt64

def matchesSignature (kind : Kind) (owner arity : UInt64) (candidate : Callable) : Bool :=
  decide (candidate.kind = kind) && candidate.owner == some owner && candidate.arity == some arity

def firstMatchingCallable (kind : Kind) (owner arity : UInt64) (candidates : List Callable) :
    Option Nat :=
  candidates.findIdx? (matchesSignature kind owner arity)

def isSuperclass (kind : Kind) : Bool :=
  decide (kind = .class ∨ kind = .enumClass)

def firstSuperclass (kinds : List Kind) : Option Nat :=
  kinds.findIdx? isSuperclass

theorem matchingCallableAbsent (kind : Kind) (owner arity : UInt64) (candidates : List Callable) :
    firstMatchingCallable kind owner arity candidates = none ↔
      ∀ candidate ∈ candidates,
        ¬ (candidate.kind = kind ∧ candidate.owner = some owner ∧ candidate.arity = some arity) := by
  simp [firstMatchingCallable, List.findIdx?_eq_none_iff, matchesSignature]

theorem matchingCallableFirst (kind : Kind) (owner arity : UInt64) (rest : List Callable) :
    firstMatchingCallable kind owner arity (⟨kind, some owner, some arity⟩ :: rest) = some 0 := by
  simp [firstMatchingCallable, List.findIdx?_cons, matchesSignature]

theorem superclassFirst (kind : Kind) (rest : List Kind) (eligible : isSuperclass kind = true) :
    firstSuperclass (kind :: rest) = some 0 := by
  simp [firstSuperclass, List.findIdx?_cons, eligible]

theorem superclassSkipsOther (kind : Kind) (rest : List Kind) (ineligible : isSuperclass kind = false) :
    firstSuperclass (kind :: rest) = (firstSuperclass rest).map (· + 1) := by
  simp [firstSuperclass, List.findIdx?_cons, ineligible]

end ParserProofs.LombokSignatureSelection

end
