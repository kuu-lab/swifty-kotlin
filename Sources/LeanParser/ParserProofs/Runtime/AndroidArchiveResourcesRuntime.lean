import ParserProofs.ArchivePackagingPlans

section

/- Original module: AndroidAAREntry. -/

namespace ParserProofs.Runtime.AndroidAAREntry

structure Input where
  bytes : ByteArray

structure Result where
  kind : UInt8

-- @describe word ParserProofs.Runtime.AndroidAAREntry.run
def run (input : Input) : Result :=
  ⟨match ParserProofs.AndroidAAREntry.classify input.bytes.toList with
  | .ignored => 0
  | .classpathJar => 1
  | .resource => 2
  | .asset => 3
  | .nativeLibrary => 4
  | .manifest => 5⟩

end ParserProofs.Runtime.AndroidAAREntry

end

section

/- Original module: AndroidJavaResources. -/

namespace ParserProofs.Runtime.AndroidJavaResources

structure Input where
  bytes : ByteArray
  pathLength : Nat

structure Result where
  included : Bool

-- @describe word ParserProofs.Runtime.AndroidJavaResources.run
def run (input : Input) : Result :=
  let bytes := input.bytes.toList
  ⟨ParserProofs.AndroidJavaResources.isPackaged
    (bytes.take input.pathLength) (bytes.drop input.pathLength)⟩

end ParserProofs.Runtime.AndroidJavaResources

end
