import ParserProofs.Runtime.FrontendLexerRuntime

set_option warningAsError true

namespace ParserProofs.KotlinStringEscapeDecoding

open ParserProofs.Runtime.LexerByteScans (SmallByteSlice hexDigitValue scanUnicodeEscape)

private def simpleEscape : UInt8 → Option Nat
  | 0x6E => some 0x0A
  | 0x74 => some 0x09
  | 0x72 => some 0x0D
  | 0x22 => some 0x22
  | 0x27 => some 0x27
  | 0x5C => some 0x5C
  | 0x24 => some 0x24
  | 0x62 => some 0x08
  | _ => none

private def unicodeAt (input : ByteArray) (start : Nat) : Option Nat := do
  let escapeLetter ← input[start]?
  if escapeLetter != 0x75 then none else
    let first ← input[start + 1]?
    let second ← input[start + 2]?
    let third ← input[start + 3]?
    let fourth ← input[start + 4]?
    -- Swift's UInt32 radix parser also accepted a leading plus and negative zero.
    if first == 0x2B || first == 0x2D then
      let a ← hexDigitValue second
      let b ← hexDigitValue third
      let c ← hexDigitValue fourth
      let value := a.val * 256 + b.val * 16 + c.val
      if first == 0x2B || value == 0 then some value else none
    else
      let slice : SmallByteSlice := ⟨5, escapeLetter, first, second, third, fourth⟩
      return (← scanUnicodeEscape slice).codeUnit.val

private def combineSurrogates (high low : Nat) : Nat :=
  0x10000 + (high - 0xD800) * 1024 + (low - 0xDC00)

theorem combinedSurrogateIsSupplementary (high low : Nat)
    (highRange : 0xD800 ≤ high ∧ high ≤ 0xDBFF)
    (lowRange : 0xDC00 ≤ low ∧ low ≤ 0xDFFF) :
    0x10000 ≤ combineSurrogates high low ∧ combineSurrogates high low ≤ 0x10FFFF := by
  unfold combineSurrogates
  omega

structure Edit where
  start : Nat
  endOffset : Nat
  scalar : Option Nat
  deriving DecidableEq, Repr

private def unicodeEdit (input : ByteArray) (cursor : Nat) : Option Edit := do
  let first ← unicodeAt input (cursor + 1)
  if (0xD800 ≤ first && first ≤ 0xDBFF) && input[cursor + 6]? == some 0x5C then
    if let some low := unicodeAt input (cursor + 7) then
      if 0xDC00 ≤ low && low ≤ 0xDFFF then
        return ⟨cursor, cursor + 12, some (combineSurrogates first low)⟩
  return ⟨cursor, cursor + 6, some first⟩

private def scan (input : ByteArray) (cursor : Nat) (edits : Array Edit) : Nat → Array Edit
  | 0 => edits
  | fuel + 1 =>
    if cursor ≥ input.size then edits
    else if input[cursor]? != some 0x5C then scan input (cursor + 1) edits fuel
    else
      match input[cursor + 1]? with
      | none => edits
      | some 0x75 =>
        match unicodeEdit input cursor with
        | none => scan input (cursor + 2) edits fuel
        | some edit => scan input edit.endOffset (edits.push edit) fuel
      | some next =>
        let edit := match simpleEscape next with
          | some scalar => ⟨cursor, cursor + 2, some scalar⟩
          | none => ⟨cursor, cursor + 1, none⟩
        scan input (cursor + 2) (edits.push edit) fuel

def decode (input : ByteArray) : Array Edit :=
  scan input 0 #[] input.size

example : decode ⟨#[0x5C, 0x75, 0x44, 0x38, 0x30, 0x30, 0x5C, 0x75, 0x44, 0x43, 0x30, 0x30]⟩ =
    #[⟨0, 12, some 0x10000⟩] := by native_decide

example : decode ⟨#[0x5C, 0x75, 0x44, 0x38, 0x30, 0x30, 0x5C, 0x75, 0x44, 0x38, 0x30, 0x30]⟩ =
    #[⟨0, 6, some 0xD800⟩, ⟨6, 12, some 0xD800⟩] := by native_decide

example : decode ⟨#[0x5C, 0x75, 0x30, 0x5C, 0x6E, 0x5C]⟩ =
    #[⟨3, 5, some 0x0A⟩] := by native_decide

end ParserProofs.KotlinStringEscapeDecoding
