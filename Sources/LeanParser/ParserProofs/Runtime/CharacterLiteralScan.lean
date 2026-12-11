import ParserProofs.CharacterLiteralRecovery
import ParserProofs.LexerEscapes
import ParserProofs.Runtime.LexerByteScans

set_option warningAsError true

namespace ParserProofs.Runtime.CharacterLiteralScan

open CharacterLiteralRecovery (isLineBreak)
open LexerByteScans (SmallByteSlice scanUnicodeEscape scanUTF8Scalar)

inductive Problem where
  | unterminated
  | empty
  | incompleteEscape
  | invalidEscape
  | invalidUnicode
  | invalidUTF8
  | nonBMP
  | surplus
  deriving DecidableEq, Repr

structure Diagnostic where
  problem : Problem
  start : Nat
  stop : Nat
  deriving DecidableEq, Repr

structure Result where
  value : Fin 65536
  tokenEnd : Nat
  cursor : Nat
  diagnostics : List Diagnostic
  deriving DecidableEq, Repr

private def smallSlice (read : Nat → UInt8) (count start width : Nat) : SmallByteSlice :=
  let size := min width (count - start)
  let byteAt (index : Nat) := if index < size then read (start + index) else 0
  ⟨size, byteAt 0, byteAt 1, byteAt 2, byteAt 3, byteAt 4⟩

private structure Content where
  value : Fin 65536
  cursor : Nat
  diagnostic : Option Diagnostic := none

private def decodeContent (read : Nat → UInt8) (count start cursor : Nat) (first : UInt8) : Content :=
  if first == 0x5C then
    let escape := read (cursor + 1)
    if escape == 0x75 then
      match scanUnicodeEscape (smallSlice read count (cursor + 1) 5) with
      | some result => ⟨result.codeUnit, cursor + 6, none⟩
      | none => ⟨0, cursor + 2, some ⟨.invalidUnicode, cursor, min (cursor + 6) count⟩⟩
    else
      match LexerEscapes.simpleEscape escape.toNat with
      | some value => ⟨value, cursor + 2, none⟩
      | none => ⟨0, cursor + 2, some ⟨.invalidEscape, cursor, cursor + 2⟩⟩
  else if ascii : first.toNat < 128 then
    ⟨⟨first.toNat, by omega⟩, cursor + 1, none⟩
  else
    match scanUTF8Scalar (smallSlice read count cursor 4) with
    | none => ⟨0, cursor + 1, some ⟨.invalidUTF8, cursor, cursor + 1⟩⟩
    | some result =>
      let next := cursor + result.width.byteCount
      if fits : result.scalar < 65536 then
        ⟨⟨result.scalar, fits⟩, next, none⟩
      else
        ⟨0, next, some ⟨.nonBMP, start, min (next + 1) count⟩⟩

private def finish (read : Nat → UInt8) (count start : Nat) (content : Content) : Result :=
  let cursor := content.cursor
  let diagnostics := content.diagnostic.toList
  if cursor >= count || isLineBreak (read cursor) then
    ⟨content.value, cursor, cursor, diagnostics ++ [⟨.unterminated, start, cursor⟩]⟩
  else if read cursor == 0x27 then
    ⟨content.value, cursor + 1, cursor + 1, diagnostics⟩
  else
    let diagnostics := if content.diagnostic.isSome then diagnostics
      else [⟨.surplus, start, cursor + 1⟩]
    let (stop, closed) := CharacterLiteralRecovery.scan read cursor (count - cursor)
    let diagnostics := if closed then diagnostics
      else diagnostics ++ [⟨.unterminated, start, min (stop + 1) count⟩]
    ⟨content.value, stop, stop, diagnostics⟩

def scan (read : Nat → UInt8) (count start : Nat) : Result :=
  let cursor := start + 1
  if cursor >= count then
    ⟨0, cursor, cursor, [⟨.unterminated, start, cursor⟩]⟩
  else
    let first := read cursor
    if isLineBreak first then
      ⟨0, cursor, cursor, [⟨.unterminated, start, cursor⟩]⟩
    else if first == 0x27 then
      ⟨0, cursor + 1, cursor + 1, [⟨.empty, start, cursor + 1⟩]⟩
    else if first == 0x5C && cursor + 1 == count then
      ⟨0, count, cursor, [⟨.incompleteEscape, start, count⟩]⟩
    else
      finish read count start (decodeContent read count start cursor first)

@[extern "kswiftk_lean_char_literal_read_byte"]
private opaque readByte (buffer index : USize) : UInt8

@[extern "kswiftk_lean_char_literal_write_word"]
private opaque writeWord (buffer index : USize) (word : UInt64) : IO Unit

private def Problem.code : Problem → UInt64
  | .unterminated => 1
  | .empty => 2
  | .incompleteEscape => 3
  | .invalidEscape => 4
  | .invalidUnicode => 5
  | .invalidUTF8 => 6
  | .nonBMP => 7
  | .surplus => 8

@[export kswiftk_lean_char_literal_scan]
def scanBuffer (buffer count start output capacity : USize) : IO UInt64 := do
  if start >= count || readByte buffer start != 0x27 then
    return 0
  let read (index : Nat) := if index < count.toNat then readByte buffer index.toUSize else 0
  let result := scan read count.toNat start.toNat
  let written := 3 + 3 * result.diagnostics.length
  if capacity.toNat < written then
    return 0
  writeWord output 0 result.value.val.toUInt64
  writeWord output 1 result.tokenEnd.toUInt64
  writeWord output 2 result.cursor.toUInt64
  let mut index : USize := 3
  for diagnostic in result.diagnostics do
    writeWord output index diagnostic.problem.code
    writeWord output (index + 1) diagnostic.start.toUInt64
    writeWord output (index + 2) diagnostic.stop.toUInt64
    index := index + 3
  return written.toUInt64

end ParserProofs.Runtime.CharacterLiteralScan
