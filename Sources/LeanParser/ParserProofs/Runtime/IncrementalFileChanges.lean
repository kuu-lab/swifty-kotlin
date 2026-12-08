import Init

namespace ParserProofs.Runtime.IncrementalFileChanges

structure ScanInput where
  rows : Array UInt64

structure ScanResult where
  positions : Array UInt64

def hasChanged (requested : Bool) (current previous : UInt64) : Bool :=
  if requested then current == 0 || previous == 0 || current != previous
  else previous != 0

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let mut positions := #[]
  for row in [:input.rows.size / 3] do
    let offset := row * 3
    let requested := input.rows.getD offset 0 == 1
    let current := input.rows.getD (offset + 1) 0
    let previous := input.rows.getD (offset + 2) 0
    if hasChanged requested current previous then
      positions := positions.push row.toUInt64
  return ⟨positions⟩

end ParserProofs.Runtime.IncrementalFileChanges
