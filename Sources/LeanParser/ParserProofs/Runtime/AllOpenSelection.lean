import ParserProofs.AllOpenSelection
import ParserProofs.Runtime.PluginSelection

namespace ParserProofs.Runtime.AllOpenSelection

open ParserProofs.AllOpenSelection
open ParserProofs.Runtime.PluginSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

private def readEntity (bytes : ByteArray) (position : Nat) : Option (Entity × Nat) := do
  let (kind, position) ← readWord bytes position
  let (parent, position) ← readWord bytes position
  let (privateFlag, position) ← readWord bytes position
  let (flags, position) ← readWord bytes position
  let (annotations, position) ← readAnnotations bytes position
  some (⟨kind, parent, privateFlag != 0, flags, annotations⟩, position)

def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes (readEntity input.bytes) with
  | none => ⟨#[0]⟩
  | some (triggers, entities) => ⟨packSelection (selectOpen triggers entities)⟩

end ParserProofs.Runtime.AllOpenSelection
