namespace ParserProofs.Runtime.AnnotationArgumentRanges

structure Input where
  tokens : ByteArray
  offset : UInt64
  argumentStart : UInt64
  parenDepth : UInt64
  bracketDepth : UInt64
  braceDepth : UInt64

structure Result where
  nextIndex : UInt64
  argumentStart : UInt64
  parenDepth : UInt64
  bracketDepth : UInt64
  braceDepth : UInt64
  ranges : Array UInt64

/- Delimiter tags: ( ) [ ] { } , = 1 through 7. Ranges are absolute
   half-open pairs. Only a separator or the outer ')' commits a range. -/
-- @describe word
def run (input : Input) : Result := Id.run do
  let mut index := input.offset
  let mut argumentStart := input.argumentStart
  let mut paren := input.parenDepth.toNat
  let mut bracket := input.bracketDepth.toNat
  let mut brace := input.braceDepth.toNat
  let mut ranges := #[]
  for token in input.tokens do
    match token with
    | 1 => paren := paren + 1
    | 2 => paren := paren - 1
    | 3 => bracket := bracket + 1
    | 4 => bracket := bracket - 1
    | 5 => brace := brace + 1
    | 6 => brace := brace - 1
    | _ => pure ()
    let closed := paren == 0
    if closed || (token == 7 && paren == 1 && bracket == 0 && brace == 0) then
      if argumentStart < index then
        ranges := ranges.push argumentStart |>.push index
      argumentStart := index + 1
    index := index + 1
    if closed then break
  return ⟨index, argumentStart, paren.toUInt64, bracket.toUInt64, brace.toUInt64, ranges⟩

end ParserProofs.Runtime.AnnotationArgumentRanges
