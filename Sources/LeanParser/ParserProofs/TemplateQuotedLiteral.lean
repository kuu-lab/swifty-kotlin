namespace ParserProofs.TemplateQuotedLiteral

private def isTripleQuote (readByte : Nat → UInt8) (cursor : Nat) : Bool :=
  readByte cursor == 0x22 && readByte (cursor + 1) == 0x22 && readByte (cursor + 2) == 0x22

private def scanRaw (readByte : Nat → UInt8) (count cursor : Nat) : Nat :=
  if cursor + 2 < count then
    if isTripleQuote readByte cursor then cursor + 3
    else scanRaw readByte count (cursor + 1)
  else count
termination_by count - cursor

private def scanOrdinary (readByte : Nat → UInt8) (quote : UInt8) (count cursor : Nat) : Nat :=
  if cursor < count then
    let current := readByte cursor
    if current == quote then cursor + 1
    else if current == 0x5C then
      if cursor + 1 < count then scanOrdinary readByte quote count (cursor + 2)
      else count
    else scanOrdinary readByte quote count (cursor + 1)
  else count
termination_by count - cursor

def scan (readByte : Nat → UInt8) (count start : Nat) : Nat :=
  if start < count then
    let quote := readByte start
    if quote == 0x22 || quote == 0x27 then
      if start + 2 < count && isTripleQuote readByte start then
        scanRaw readByte count (start + 3)
      else
        scanOrdinary readByte quote count (start + 1)
    else start
  else count

end ParserProofs.TemplateQuotedLiteral
