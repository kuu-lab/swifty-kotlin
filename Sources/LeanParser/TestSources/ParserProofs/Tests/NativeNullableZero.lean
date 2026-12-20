import ParserProofs.Runtime.NativeNullableZero

namespace ParserProofs.Tests.NativeNullableZero

open ParserProofs.Runtime.NativeNullableZero

#guard (run ⟨.nullablePrimitive, false, false⟩).preservesZero
#guard (run ⟨.platformPrimitive, false, false⟩).preservesZero
#guard !(run ⟨.primitive, false, false⟩).preservesZero

end ParserProofs.Tests.NativeNullableZero
