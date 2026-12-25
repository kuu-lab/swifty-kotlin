import ParserProofs.AndroidArchiveResources

namespace ParserProofs.Runtime.AndroidJavaResources

structure Input where
  bytes : ByteArray
  pathLength : Nat

structure Result where
  included : Bool

-- @describe word
def run (input : Input) : Result :=
  let bytes := input.bytes.toList
  ⟨ParserProofs.AndroidJavaResources.isPackaged
    (bytes.take input.pathLength) (bytes.drop input.pathLength)⟩

end ParserProofs.Runtime.AndroidJavaResources
