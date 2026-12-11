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
