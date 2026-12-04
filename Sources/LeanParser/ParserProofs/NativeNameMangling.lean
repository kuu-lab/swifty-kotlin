set_option warningAsError true

namespace ParserProofs.NativeNameMangling

abbrev NMBytes := List UInt8

structure NMComponent where
  bytes : NMBytes
  characterCount : Nat
  deriving DecidableEq

structure NMInput where
  moduleName : NMBytes
  fqComponents : List NMComponent
  symbolKind : Nat
  declKind : Nat
  signature : NMBytes
  deriving DecidableEq

private def ascii (c : Char) : UInt8 :=
  UInt8.ofNat c.toNat

private def asciiBytes (s : String) : NMBytes :=
  s.toUTF8.toList

private def decimalBytes (n : Nat) : NMBytes :=
  asciiBytes (Nat.repr n)

private def nmJoin (separator : UInt8) : List NMBytes → NMBytes
  | [] => []
  | [part] => part
  | part :: rest => part ++ [separator] ++ nmJoin separator rest

private def nmEncodeComponent (component : NMComponent) : NMBytes :=
  decimalBytes component.characterCount ++ component.bytes

private def nmKindBytes (symbolKind declKind : Nat) : NMBytes :=
  match declKind with
  | 1 => asciiBytes "G"
  | 2 => asciiBytes "S"
  | _ =>
    match symbolKind with
    | 0 => asciiBytes "N"
    | 1 => asciiBytes "C"
    | 2 => asciiBytes "I"
    | 3 => asciiBytes "O"
    | 4 => asciiBytes "E"
    | 5 => asciiBytes "A"
    | 6 => asciiBytes "T"
    | 7 => asciiBytes "F"
    | 8 => asciiBytes "K"
    | 9 => asciiBytes "P"
    | 10 => asciiBytes "D"
    | 11 => asciiBytes "BF"
    | 12 => asciiBytes "Y"
    | 13 => asciiBytes "V"
    | 14 => asciiBytes "L"
    | _ => asciiBytes "B"

def nmBase (input : NMInput) : NMBytes :=
  asciiBytes "_KK_" ++ input.moduleName ++ asciiBytes "__" ++
    nmJoin (ascii '_') (input.fqComponents.map nmEncodeComponent) ++
    asciiBytes "__" ++ nmKindBytes input.symbolKind input.declKind ++
    asciiBytes "__" ++ input.signature

private def fnvStep (hash : UInt32) (byte : UInt8) : UInt32 :=
  (hash ^^^ UInt32.ofNat byte.toNat) * UInt32.ofNat 16777619

def nmFnv1a32 (bytes : NMBytes) : UInt32 :=
  bytes.foldl fnvStep (UInt32.ofNat 2166136261)

private def nmHexNibble (value : Nat) : UInt8 :=
  if value < 10 then UInt8.ofNat (48 + value) else UInt8.ofNat (87 + value)

private def nmHexByte (hash : Nat) (index : Nat) : UInt8 :=
  nmHexNibble (Nat.land (Nat.shiftRight hash ((7 - index) * 4)) 15)

def nmFnv1a32Hex (bytes : NMBytes) : NMBytes :=
  let hash := (nmFnv1a32 bytes).toNat
  (List.range 8).map (nmHexByte hash)

def nmMangle (input : NMInput) : NMBytes :=
  let base := nmBase input
  base ++ asciiBytes "__" ++ nmFnv1a32Hex base

theorem nmMangle_suffix_is_fnv1a32_of_base (input : NMInput) :
    nmMangle input = nmBase input ++ asciiBytes "__" ++ nmFnv1a32Hex (nmBase input) := by
  simp [nmMangle]

theorem nmGetter_component_kind_and_hash_layout :
    nmMangle {
      moduleName := asciiBytes "M"
      fqComponents := [⟨asciiBytes "p", 1⟩]
      symbolKind := 9
      declKind := 1
      signature := asciiBytes "_"
    } =
      asciiBytes "_KK_M__1p__G_____8cc42f6d" := by
  native_decide

theorem nmCombining_character_uses_supplied_character_count :
    nmBase {
      moduleName := asciiBytes "M"
      fqComponents := [⟨[0x65, 0xCC, 0x81], 1⟩]
      symbolKind := 7
      declKind := 0
      signature := asciiBytes "_"
    } = asciiBytes "_KK_M__1é__F___" := by
  native_decide

end ParserProofs.NativeNameMangling
