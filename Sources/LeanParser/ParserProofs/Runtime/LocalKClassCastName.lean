import ParserProofs.ReflectionTypePlanning

namespace ParserProofs.Runtime.LocalKClassCastName

open ParserProofs.LocalKClassCastName

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

private def declaration (words : Array UInt64) (offset : Nat) : Declaration :=
  let signed := fun index => words[offset + index]!.toInt64.toInt
  ⟨signed 0, signed 1, ⟨signed 2, signed 3, signed 4⟩,
    words[offset + 5]! != 0, words[offset + 6]! != 0⟩

private def readText (words : Array UInt64) (start : Nat) : Option (String × Nat) := do
  let length := (← words[start]?).toNat
  let finish := start + 1 + length
  if finish > words.size then none
  else
    let mut bytes := ByteArray.empty
    for index in [start + 1:finish] do
      let word := words[index]!
      if word > 255 then return ← none
      bytes := bytes.push word.toUInt8
    return (← String.fromUTF8? bytes, finish)

private def readName (words : Array UInt64) : Option (Option String) := do
  let ordinal := (← words[1]?).toNat
  let count := (← words[2]?).toNat
  if count > words.size - 3 then return ← none
  let mut offset := 3
  let mut components := []
  for _ in [:count] do
    let (component, next) ← readText words offset
    components := component :: components
    offset := next
  let (name, finish) ← readText words offset
  if finish != words.size then return ← none
  return render components.reverse name ordinal

-- @describe word
def run (input : Input) : Result := Id.run do
  let words := input.words
  match (words[0]? : Option UInt64) with
  | some 0 =>
    if words.size < 8 || (words.size - 8) % 7 != 0 then return ⟨#[2]⟩
    let mut declarations := []
    for index in [:((words.size - 8) / 7)] do
      declarations := declaration words (8 + index * 7) :: declarations
    match plan (declaration words 1) declarations.reverse with
    | none => return ⟨#[1]⟩
    | some (owner, ordinal) => return ⟨#[0, owner.toInt64.toUInt64, UInt64.ofNat ordinal]⟩
  | some 1 =>
    match readName words with
    | none => return ⟨#[2]⟩
    | some none => return ⟨#[1]⟩
    | some (some name) =>
      return ⟨name.toUTF8.data.foldl (fun output byte => output.push byte.toUInt64) #[0]⟩
  | _ => return ⟨#[2]⟩

end ParserProofs.Runtime.LocalKClassCastName
