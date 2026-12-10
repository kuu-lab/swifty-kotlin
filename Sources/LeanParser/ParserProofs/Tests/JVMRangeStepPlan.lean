import ParserProofs.JVMRangeStepPlan

namespace ParserProofs.Tests.JVMRangeStepPlan

open ParserProofs.JVMRangeStepPlan

example : plan ⟨.intRange, true, true, true, true⟩ .int .int 0 =
    some ⟨.int, .int, .intLiteralAsInt⟩ := by decide

example : plan ⟨.other, true, false, true, false⟩ .int .int 0 =
    some ⟨.char, .int, .intLiteralAsInt⟩ := by decide

example : plan ⟨.other, false, false, true, true⟩ .int .int 0 =
    some ⟨.long, .long, .intLiteralAsLong⟩ := by decide

example : plan ⟨.other, false, true, true, true⟩ .other .other 0 = none := by decide

example : plan ⟨.charProgression, false, false, false, false⟩ .long .other 0 =
    some ⟨.char, .int, .longLiteralRequiresLong⟩ := by decide

example : plan ⟨.intProgression, false, false, false, false⟩ .int .int 0x0000000080000000 =
    some ⟨.int, .int, .intLiteralOutOfRange⟩ := by decide

example : plan ⟨.intProgression, false, false, false, false⟩ .other .long 0 =
    some ⟨.int, .int, .valueRequiresInt⟩ := by decide

example : plan ⟨.longRange, false, false, false, false⟩ .other .int 0 =
    some ⟨.long, .long, .valueRequiresLong⟩ := by decide

example : plan ⟨.longRange, false, false, false, false⟩ .other .long 0 =
    some ⟨.long, .long, .convert⟩ := by decide

end ParserProofs.Tests.JVMRangeStepPlan
