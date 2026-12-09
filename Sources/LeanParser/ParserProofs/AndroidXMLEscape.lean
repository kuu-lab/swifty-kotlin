namespace ParserProofs.AndroidXMLEscape

private def appendEscapedByte (output : ByteArray) (byte : UInt8) : ByteArray :=
  if byte = '&'.toUInt8 then output ++ "&amp;".toUTF8
  else if byte = '<'.toUInt8 then output ++ "&lt;".toUTF8
  else if byte = '>'.toUInt8 then output ++ "&gt;".toUTF8
  else if byte = '"'.toUInt8 then output ++ "&quot;".toUTF8
  else output.push byte

theorem appendEscapedByte_preservesOtherBytes (output : ByteArray) (byte : UInt8)
    (amp : byte ≠ '&'.toUInt8) (lt : byte ≠ '<'.toUInt8)
    (gt : byte ≠ '>'.toUInt8) (quot : byte ≠ '"'.toUInt8) :
    appendEscapedByte output byte = output.push byte := by
  simp [appendEscapedByte, amp, lt, gt, quot]

def escape (input : ByteArray) : ByteArray :=
  input.foldl appendEscapedByte (ByteArray.emptyWithCapacity input.size)

end ParserProofs.AndroidXMLEscape
