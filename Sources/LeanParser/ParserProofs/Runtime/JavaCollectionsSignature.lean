import ParserProofs.JavaCollectionsPlatform

namespace ParserProofs.Runtime.JavaCollectionsSignature

structure ScanInput where
  methodAndArguments : ByteArray
  methodLength : UInt64

structure ScanResult where
  isPlatform : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.JavaCollectionsPlatform.isPlatformSignature
    input.methodAndArguments.toList input.methodLength.toNat⟩

end ParserProofs.Runtime.JavaCollectionsSignature
