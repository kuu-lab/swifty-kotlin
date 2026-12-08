namespace ParserProofs.Runtime.AnnotationStringFold

structure Input where
  tokens : Array UInt64

structure Result where
  named : Bool
  operands : Array UInt64

/- Each token is [tag, dollarCountBits]. Tags 1 through 4 are name, '=', '+',
   and text. Tags 5 through 8 are regular, raw, multi-dollar regular, and
   multi-dollar raw quotes. Each accepted operand is [textStart, textEnd, raw]. -/
-- @describe word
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
