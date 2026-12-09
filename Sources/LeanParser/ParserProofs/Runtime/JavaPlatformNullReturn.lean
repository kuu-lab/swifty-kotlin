import ParserProofs.JavaPlatformNullReturningSignatures

namespace ParserProofs.Runtime.JavaPlatformNullReturn

open ParserProofs.JavaPlatformNullReturningSignatures

structure ReturnInput where
  kind : UInt8
  nullable : UInt8
  isClassParameter : UInt8

structure ReturnResult where
  adjustment : UInt8

def decodeKind (tag : UInt8) : TypeKind :=
  match tag.toNat with
  | 1 => .typeParameter
  | 2 => .classType
  | 3 => .stringOrAny
  | _ => .other

-- @describe scalar
def run (input : ReturnInput) : ReturnResult :=
  match returnAdjustment (decodeKind input.kind) (input.nullable != 0) (input.isClassParameter != 0) with
  | .keep => ⟨0⟩
  | .makePlatform => ⟨1⟩
  | .makePlatformWithArguments => ⟨2⟩

end ParserProofs.Runtime.JavaPlatformNullReturn
