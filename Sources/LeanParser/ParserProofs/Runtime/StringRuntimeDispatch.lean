namespace ParserProofs.Runtime.StringRuntimeDispatch

structure CallSpec where
  linkName : String
  canThrow : Bool := false

def select (member : String) : Nat → Option CallSpec
  | 0 => match member with
    | "lowercase" => some { linkName := "kk_string_lowercase_flat" }
    | "uppercase" => some { linkName := "kk_string_uppercase_flat" }
    | "toDouble" => some { linkName := "__kk_string_toDouble_flat", canThrow := true }
    | "toDoubleOrNull" => some { linkName := "__kk_string_toDoubleOrNull_flat" }
    | "toFloatOrNull" => some { linkName := "__kk_string_toFloatOrNull_flat" }
    | "toRegex" => some { linkName := "__kk_string_toRegex_flat" }
    | "firstOrNull" => some { linkName := "__kk_string_firstOrNull_flat" }
    | "lastOrNull" => some { linkName := "__kk_string_lastOrNull_flat" }
    | "singleOrNull" => some { linkName := "__kk_string_singleOrNull_flat" }
    | _ => none
  | 1 => match member with
    | "get" => some { linkName := "__kk_string_get_flat" }
    | "compareTo" => some { linkName := "kk_string_compareTo_flat" }
    | "matches" => some { linkName := "__kk_string_matches_regex_flat" }
    | "encodeToByteArray" => some { linkName := "__kk_string_encodeToByteArray_charset_flat" }
    | "toByteArray" => some { linkName := "__kk_string_toByteArray_charset_flat" }
    | _ => none
  | _ => none

theorem select_unsupported_arity (member : String) (extra : Nat) :
    select member (extra + 2) = none := by
  rfl

structure ScanInput where
  member : ByteArray
  arity : UInt64

structure ScanResult where
  canThrow : Bool
  linkNameBytes : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match (String.fromUTF8? input.member).bind (select · input.arity.toNat) with
  | some spec => ⟨spec.canThrow, spec.linkName.toUTF8.data.map (·.toUInt64)⟩
  | none => ⟨false, #[]⟩

end ParserProofs.Runtime.StringRuntimeDispatch
