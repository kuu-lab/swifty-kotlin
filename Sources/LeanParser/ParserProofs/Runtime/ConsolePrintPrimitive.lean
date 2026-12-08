import ParserProofs.ConsolePrintPrimitive

namespace ParserProofs.Runtime.ConsolePrintPrimitive

open ParserProofs.ConsolePrintPrimitive

structure Input where
  words : Array UInt64
  nodeCount : Nat

structure Result where
  primitive : UInt8

private def decode (words : Array UInt64) (nodeCount : Nat) :
    Option (Array (Nat × Producer)) := do
  let mut producers := #[]
  let mut cursor := 0
  for _ in [0:words.size / 3] do
    if cursor == words.size then break
    let result := (← words[cursor]?).toNat
    let tag ← words[cursor + 1]?
    let payload := (← words[cursor + 2]?).toNat
    guard (result < nodeCount)
    cursor := cursor + 3
    match tag with
    | 0 =>
      guard (payload < nodeCount)
      producers := producers.push (result, .copy payload)
    | 1 =>
      guard (cursor + payload ≤ words.size)
      let bytes := (words.extract cursor (cursor + payload)).map UInt64.toUInt8
      let callee ← String.fromUTF8? ⟨bytes⟩
      producers := producers.push (result, .call callee)
      cursor := cursor + payload
    | _ => none
  guard (cursor == words.size)
  return producers

-- @describe word
def run (input : Input) : Result :=
  let primitive := (decode input.words input.nodeCount).bind (infer input.nodeCount 0)
  ⟨match primitive with
    | none => 0
    | some .boolean => 1
    | some .char => 2
    | some .int => 3
    | some .long => 4
    | some .float => 5
    | some .double => 6
    | some .ulong => 7
    | some .byte => 8
    | some .short => 9⟩

end ParserProofs.Runtime.ConsolePrintPrimitive
