import ParserProofs.Runtime.JavaPlatformNullReturn

namespace ParserProofs.Runtime.JavaPlatformNullArgument

structure ArgumentInput where
  kind : UInt8

structure ArgumentResult where
  makePlatform : UInt8

-- @describe scalar
def run (input : ArgumentInput) : ArgumentResult :=
  if ParserProofs.JavaPlatformNullReturningSignatures.adjustArgument
      (JavaPlatformNullReturn.decodeKind input.kind) then
    ⟨1⟩
  else
    ⟨0⟩

end ParserProofs.Runtime.JavaPlatformNullArgument
