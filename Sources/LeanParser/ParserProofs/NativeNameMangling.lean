import ParserProofs.GeneratedEnumCodes

set_option warningAsError true

namespace ParserProofs.NativeNameMangling

open ParserProofs.GeneratedEnumCodes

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
  let declCode := nativeNameManglingDeclCode declKind
  if declCode != "" then asciiBytes declCode
  else asciiBytes (nativeNameManglingSymbolCode symbolKind)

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

theorem nmCombining_character_uses_supplied_character_count :
    nmBase {
      moduleName := asciiBytes "M"
      fqComponents := [⟨[0x65, 0xCC, 0x81], 1⟩]
      symbolKind := symbolKindFunction
      declKind := nativeNameManglingDeclKindAutomatic
      signature := asciiBytes "_"
    } = asciiBytes "_KK_M__1é__" ++ asciiBytes (nativeNameManglingSymbolCode symbolKindFunction)
      ++ asciiBytes "___" := by
  native_decide

end ParserProofs.NativeNameMangling
