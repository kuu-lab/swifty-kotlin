set_option warningAsError true

namespace ParserProofs.NativeCFunctionSymbol

structure NameScalar where
  char : Char
  isLetter : Bool
  isAlphanumeric : Bool

def selectJvmName (arguments : List (List UInt8)) : Option (List UInt8) :=
  arguments.findSome? fun argument =>
    let trimmed := ((argument.dropWhile (· == 34)).reverse.dropWhile (· == 34)).reverse
    if trimmed.isEmpty then none else some trimmed

private def sanitize (scalars : List NameScalar) : String :=
  match scalars with
  | [] => "_"
  | first :: rest =>
    let leading :=
      if first.isLetter || first.char == '_' then [first.char]
      else if first.isAlphanumeric then ['_', first.char]
      else ['_']
    String.ofList (leading ++ rest.map fun scalar =>
      if scalar.isAlphanumeric || scalar.char == '_' then scalar.char else '_')

private def hexDigit (value : Nat) : Char :=
  Char.ofNat (if value < 10 then 48 + value else 87 + value)

def encodeNamespaceComponent (bytes : List UInt8) : String :=
  toString bytes.length ++ "x" ++ String.ofList (bytes.flatMap fun byte =>
    [hexDigit (byte.toNat / 16), hexDigit (byte.toNat % 16)])

def cFunctionSymbol (id : Int32) (declaredName jvmName facade : List NameScalar)
    (namespaceComponents : List (List UInt8)) : String :=
  let name := if jvmName.isEmpty then declaredName else jvmName
  let leading := if facade.isEmpty then "" else sanitize facade ++ "_"
  let suffix := if id < 0 then "s" ++ toString id.toInt.natAbs else toString id.toInt
  let encodedNamespace := String.intercalate "_" (namespaceComponents.map encodeNamespaceComponent)
  "kk_fn_" ++ leading ++ sanitize name ++ "_" ++ suffix ++ "__" ++ encodedNamespace

theorem first_nonempty_jvm_name_after_trimming_quotes :
    selectJvmName [[], [34, 34], [34, 120, 34], [121]] = some [120] := by
  decide

theorem renders_facade_and_jvm_name_for_minimum_symbol_id :
    cFunctionSymbol (-2147483648) [⟨'a', true, true⟩]
      [⟨'٣', false, true⟩, ⟨'́', true, true⟩, ⟨'😀', false, false⟩]
      [⟨'-', false, false⟩, ⟨'名', true, true⟩]
      [[], [0xC3, 0xA9]] = "kk_fn__名__٣́__s2147483648__0x_2xc3a9" := by
  decide

theorem namespace_punctuation_has_distinct_encodings :
    encodeNamespaceComponent [97, 45, 98] ≠ encodeNamespaceComponent [97, 95, 98] := by
  decide

end ParserProofs.NativeCFunctionSymbol
