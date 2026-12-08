import ParserProofs.CharacterLiteralRecovery

set_option warningAsError true

namespace CharacterLiteralRecovery.FFI

@[extern "kswiftk_lean_character_literal_recovery_byte"]
private opaque byteAt (base count index : USize) : UInt8

@[export kswiftk_lean_character_literal_recovery_scan]
def scanBytes (base count start : USize) : UInt64 :=
  let (endOffset, closed) := scan (fun index => byteAt base count index.toUSize) start.toNat (count.toNat - start.toNat)
  let closedBit : UInt64 := if closed then 1 else 0
  (endOffset.toUInt64 <<< 1) ||| closedBit

end CharacterLiteralRecovery.FFI
