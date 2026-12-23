import ParserProofs.TypeArgumentsEnd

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
