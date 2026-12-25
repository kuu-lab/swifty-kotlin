import ParserProofs.Runtime.NativeNullableLoweringRuntime
import BackendProofs.PhysicalValueClassPlans

section

/- Original module: NativeNullableZero. -/

namespace ParserProofs.Tests.NativeNullableZero

open ParserProofs.Runtime.NativeNullableZero

#guard (run ⟨.nullablePrimitive, false, false⟩).preservesZero
#guard (run ⟨.platformPrimitive, false, false⟩).preservesZero
#guard !(run ⟨.primitive, false, false⟩).preservesZero

end ParserProofs.Tests.NativeNullableZero

end

section

/- Original module: NativeElvis. -/

open ParserProofs.Runtime.NativeElvis

example : run ⟨0, 0, 0⟩ = ⟨0, 0, 0⟩ := by decide
example : run ⟨0, 0, 1⟩ = ⟨1, 1, 1⟩ := by decide
example : run ⟨0, 1, 0⟩ = ⟨0, 2, 0⟩ := by decide
example : run ⟨0, 1, 1⟩ = ⟨1, 0, 1⟩ := by decide
example : run ⟨1, 0, 0⟩ = ⟨2, 0, 0⟩ := by decide
example : run ⟨1, 0, 1⟩ = ⟨0, 1, 1⟩ := by decide
example : run ⟨1, 1, 0⟩ = ⟨2, 2, 0⟩ := by decide
example : run ⟨1, 1, 1⟩ = ⟨0, 0, 1⟩ := by decide

end

section

/- Original module: PhysicalTypeLowering. -/

namespace ParserProofs.Tests.PhysicalTypeLowering

#guard stringFieldCount == 4

end ParserProofs.Tests.PhysicalTypeLowering

end
