namespace ParserProofs.LinuxMappedPaths

private def isFieldSeparator (byte : UInt8) : Bool :=
  byte == ' '.toUInt8 || byte == '\t'.toUInt8

private def pathStart (bytes : ByteArray) (lineStart lineEnd : Nat) : Option Nat := Id.run do
  let mut cursor := lineStart
  for field in [0:5] do
    while cursor < lineEnd && isFieldSeparator bytes[cursor]! do
      cursor := cursor + 1
    if cursor == lineEnd then return none
    let mut executable := false
    while cursor < lineEnd && !isFieldSeparator bytes[cursor]! do
      executable := executable || bytes[cursor]! == 'x'.toUInt8
      cursor := cursor + 1
    if field == 1 && !executable then return none
  while cursor < lineEnd && isFieldSeparator bytes[cursor]! do
    cursor := cursor + 1
  if cursor < lineEnd && bytes[cursor]! == '/'.toUInt8 then
    return some cursor
  return none

def pathRanges (bytes : ByteArray) : Array (Nat × Nat) := Id.run do
  let mut ranges := #[]
  let mut lineStart := 0
  for lineEnd in [0:bytes.size + 1] do
    if lineEnd == bytes.size || bytes[lineEnd]! == '\n'.toUInt8 then
      if let some start := pathStart bytes lineStart lineEnd then
        ranges := ranges.push (start, lineEnd)
      lineStart := lineEnd + 1
  return ranges

end ParserProofs.LinuxMappedPaths
