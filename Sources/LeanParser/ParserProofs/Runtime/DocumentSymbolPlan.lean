import ParserProofs.DocumentSymbolPlan

namespace ParserProofs.Runtime.DocumentSymbolPlan

open ParserProofs.DocumentSymbolPlan

structure ScanInput where
  words : Array UInt64
  children : UInt64

structure ScanResult where
  words : Array UInt64

private def decodeShape : UInt64 → Option Shape
  | 0 => some .classDecl
  | 1 => some .enumClass
  | 2 => some .interfaceDecl
  | 3 => some .objectDecl
  | 4 => some .functionDecl
  | 5 => some .immutableProperty
  | 6 => some .mutableProperty
  | 7 => some .typeAlias
  | 8 => some .enumEntry
  | _ => none

private def decodeRole : UInt64 → Option Role
  | 0 => some .topLevel
  | 1 => some .enumEntry
  | 2 => some .memberProperty
  | 3 => some .memberFunction
  | 4 => some .nestedClass
  | 5 => some .nestedObject
  | 6 => some .companion
  | _ => none

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  if input.words.size % 4 != 0 || input.children > 1 then return ⟨#[]⟩
  let count := input.words.size / 4
  let mut candidates := []
  for index in [0:count] do
    let base := index * 4
    let some shape := decodeShape input.words[base]!
      | return ⟨#[]⟩
    let some role := decodeRole input.words[base + 1]!
      | return ⟨#[]⟩
    candidates := ⟨index.toUInt64, input.words[base + 2]!, input.words[base + 3]!, shape, role⟩ ::
      candidates
  let mut words := Array.mkEmpty (2 * count)
  for candidate in order (input.children == 1) candidates.reverse do
    words := (words.push candidate.index).push (symbolKind candidate.shape candidate.role)
  return ⟨words⟩

end ParserProofs.Runtime.DocumentSymbolPlan
