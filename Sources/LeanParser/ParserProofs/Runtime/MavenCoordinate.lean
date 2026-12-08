namespace ParserProofs.Runtime.MavenCoordinate

structure Input where
  characters : ByteArray

structure Result where
  valid : Bool
  firstColon : UInt64
  secondColon : UInt64
  deriving DecidableEq

-- @describe word
def run (input : Input) : Result := Id.run do
  let invalid : Result := ⟨false, 0, 0⟩
  let mut firstColon := 0
  let mut secondColon := 0
  for i in [:input.characters.size] do
    match input.characters[i]! with
    | 0 => pure ()
    | 58 =>
      if firstColon == 0 then
        if i == 0 then return invalid
        firstColon := i
      else
        if secondColon != 0 || i == firstColon + 1 then return invalid
        secondColon := i
    | _ => return invalid
  if secondColon == 0 || secondColon + 1 == input.characters.size then
    return invalid
  return ⟨true, firstColon.toUInt64, secondColon.toUInt64⟩

example : run ⟨⟨#[0, 0, 58, 0, 58, 0]⟩⟩ = ⟨true, 2, 4⟩ := by native_decide
example : run ⟨⟨#[0, 58, 58, 0]⟩⟩ = ⟨false, 0, 0⟩ := by native_decide
example : run ⟨⟨#[0, 58, 0, 58, 0, 58, 0]⟩⟩ = ⟨false, 0, 0⟩ := by native_decide

end ParserProofs.Runtime.MavenCoordinate
