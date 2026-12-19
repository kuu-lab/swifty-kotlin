set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
-- @describe word ParserProofs.Runtime.AnnotationArgumentRanges.run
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
end

section
namespace ParserProofs.Runtime.AnnotationStringFold

structure Input where
  tokens : Array UInt64

structure Result where
  named : Bool
  operands : Array UInt64

/- Each token is [tag, dollarCountBits]. Tags 1 through 4 are name, '=', '+',
   and text. Tags 5 through 8 are regular, raw, multi-dollar regular, and
   multi-dollar raw quotes. Each accepted operand is [textStart, textEnd, raw]. -/
-- @describe word ParserProofs.Runtime.AnnotationStringFold.run
def run (input : Input) : Result := Id.run do
  let rejected : Result := ⟨false, #[]⟩
  let count := input.tokens.size / 2
  let tag := fun index => input.tokens.getD (2 * index) 0
  let dollars := fun index => input.tokens.getD (2 * index + 1) 0
  let named := count >= 2 && tag 0 == 1 && tag 1 == 2
  let mut index := if named then 2 else 0
  let mut operands := #[]
  while index < count do
    let quote := tag index
    if quote < 5 || quote > 8 then return rejected
    let openingDollars := dollars index
    index := index + 1
    let textStart := index
    while index < count && tag index == 4 do
      index := index + 1
    if index == count || tag index != quote || dollars index != openingDollars then
      return rejected
    operands := operands.push textStart.toUInt64 |>.push index.toUInt64
      |>.push (if quote == 6 || quote == 8 then 1 else 0)
    index := index + 1
    if index == count then break
    if tag index != 3 then return rejected
    index := index + 1
    if index == count then return rejected
  if operands.size < 6 then return rejected
  return ⟨named, operands⟩

end ParserProofs.Runtime.AnnotationStringFold
end
