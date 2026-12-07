namespace RawStringLineEndings

def normalize (bytes : ByteArray) : ByteArray := Id.run do
  let mut result := ByteArray.emptyWithCapacity bytes.size
  let mut previousWasCR := false
  for byte in bytes do
    if byte == 0x0D then
      result := result.push 0x0A
    else if byte != 0x0A || !previousWasCR then
      result := result.push byte
    previousWasCR := byte == 0x0D
  return result

example :
    (normalize ⟨#[0x0A, 0x0D, 0x0D, 0x0A, 0x0A, 0x0D]⟩).data =
      #[0x0A, 0x0A, 0x0A, 0x0A, 0x0A] := by native_decide

example :
    (normalize ⟨#[0xC3, 0xA9, 0x00, 0x0D, 0x0A, 0xE2, 0x80, 0xA8]⟩).data =
      #[0xC3, 0xA9, 0x00, 0x0A, 0xE2, 0x80, 0xA8] := by native_decide

end RawStringLineEndings
