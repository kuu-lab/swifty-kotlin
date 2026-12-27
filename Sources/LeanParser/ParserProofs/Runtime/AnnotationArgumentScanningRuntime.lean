import ParserProofs.TypeReferencePlans

namespace ParserProofs.Runtime.AnnotationArgumentList

open ParserProofs

structure Input where
  tokens : Array UInt64
  typeContext : Bool
  hasTrivia : Bool
  firstBatch : Bool
  lastBatch : Bool
  lookahead : UInt64
  angle : UInt64
  paren : UInt64
  bracket : UInt64
  brace : UInt64
  template : UInt64
  hasArrow : Bool

structure Result where
  complete : Bool
  consumes : Bool
  angle : UInt64
  paren : UInt64
  bracket : UInt64
  brace : UInt64
  template : UInt64
  hasArrow : Bool

private def decided (consumes : Bool) : Result :=
  ⟨true, consumes, 0, 0, 0, 0, 0, false⟩

private def track (depth : TADepth) (token : Nat) : TADepth :=
  match token with
  | 1 => { depth with angle := depth.angle + 1 }
  | 2 => { depth with angle := depth.angle - 1 }
  | _ => depth.track token

private def scan (lastBatch : Bool) (lookahead : Nat) :
    List Nat → TADepth → Bool → Result
  | [], depth, hasArrow =>
    if lastBatch then decided true
    else
      ⟨false, false, UInt64.ofNat depth.angle, UInt64.ofNat depth.paren,
        UInt64.ofNat depth.bracket, UInt64.ofNat depth.brace, UInt64.ofNat depth.template, hasArrow⟩
  | token :: rest, depth, hasArrow =>
    let nextDepth := track depth token
    let nextHasArrow := hasArrow ||
      (token == 11 && depth.paren > 0 && depth.angle == 0 &&
        depth.bracket == 0 && depth.brace == 0 && depth.template == 0)
    if token == 4 && nextDepth.paren == 0 then
      decided (!nextHasArrow && rest.headD lookahead != 11)
    else scan lastBatch lookahead rest nextDepth nextHasArrow

-- Token classes 0–10 match the annotation type-argument scan. 11 is `->`
-- and 12 is either property keyword (`val` or `var`). Tokens start after `(`.
-- @describe word ParserProofs.Runtime.AnnotationArgumentList.run
def run (input : Input) : Result :=
  if !input.typeContext then decided true
  else if input.firstBatch && input.tokens[0]? == some 12 then decided false
  else if !input.hasTrivia then decided true
  else
    scan input.lastBatch input.lookahead.toNat (input.tokens.toList.map UInt64.toNat)
      ⟨input.angle.toNat, input.paren.toNat, input.bracket.toNat, input.brace.toNat,
        input.template.toNat⟩ input.hasArrow

theorem declaration_consumes (input : Input) (h : input.typeContext = false) :
    (run input).complete = true ∧ (run input).consumes = true := by
  simp [run, h, decided]

theorem property_does_not_consume (input : Input) (typeContext : input.typeContext = true)
    (firstBatch : input.firstBatch = true) (property : input.tokens[0]? = some 12) :
    (run input).complete = true ∧ (run input).consumes = false := by
  simp [run, typeContext, firstBatch, property, decided]

theorem unfinished_final_batch_consumes (lookahead : Nat) (depth : TADepth) (hasArrow : Bool) :
    (scan true lookahead [] depth hasArrow).consumes = true := rfl

end ParserProofs.Runtime.AnnotationArgumentList

/-
Record-shaped type-arguments end scan for the generated scan binding.
-/

namespace ParserProofs.Runtime.TypeArgumentsEnd

open ParserProofs

structure Input where
  tokens : Array UInt64
  startPos : UInt64

structure Result where
  endIndex : UInt64

-- @describe word ParserProofs.Runtime.TypeArgumentsEnd.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (taScan (input.tokens.toList.map (·.toNat)) input.startPos.toNat)⟩

end ParserProofs.Runtime.TypeArgumentsEnd

section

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

end
