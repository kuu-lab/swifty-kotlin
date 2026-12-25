import ParserProofs.AndroidArchiveResources

namespace ParserProofs.Runtime.AndroidAAREntry

structure Input where
  bytes : ByteArray

structure Result where
  kind : UInt8

-- @describe word
def run (input : Input) : Result :=
  ⟨match ParserProofs.AndroidAAREntry.classify input.bytes.toList with
  | .ignored => 0
  | .classpathJar => 1
  | .resource => 2
  | .asset => 3
  | .nativeLibrary => 4
  | .manifest => 5⟩

end ParserProofs.Runtime.AndroidAAREntry
