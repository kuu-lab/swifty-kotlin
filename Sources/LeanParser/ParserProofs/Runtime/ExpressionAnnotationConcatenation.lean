namespace ParserProofs.Runtime.ExpressionAnnotationConcatenation

structure Input where
  tokens : ByteArray

structure Result where
  argumentIndices : Array UInt64

/- Tokens start after the opening '('. Tags 1 through 8 are ( ) [ ] { } , +. -/
-- @describe word
def run (input : Input) : Result := Id.run do
  let mut paren : Nat := 1
  -- Unmatched closers keep later commas nested until the corresponding depth recovers.
  let mut bracket : Int := 0
  let mut brace : Int := 0
  let mut argument : UInt64 := 0
  let mut hasPlus := false
  let mut argumentIndices := #[]
  for token in input.tokens do
    match token with
    | 1 => paren := paren + 1
    | 2 => paren := paren - 1
    | 3 => bracket := bracket + 1
    | 4 => bracket := bracket - 1
    | 5 => brace := brace + 1
    | 6 => brace := brace - 1
    | 7 =>
      if paren == 1 && bracket == 0 && brace == 0 then
        argument := argument + 1
        hasPlus := false
    | 8 =>
      if !hasPlus then
        argumentIndices := argumentIndices.push argument
        hasPlus := true
    | _ => pure ()
    if paren == 0 then break
  return ⟨argumentIndices⟩

end ParserProofs.Runtime.ExpressionAnnotationConcatenation
