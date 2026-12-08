import ParserProofs.AnnotationMemberType

namespace ParserProofs.Runtime.AnnotationMemberType

open ParserProofs.AnnotationMemberType

structure ScanInput where
  bytes : ByteArray
  nodeCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let legal := isLegal input.bytes.toList input.nodeCount.toNat
  ⟨#[if legal then 1 else 0]⟩

end ParserProofs.Runtime.AnnotationMemberType
