import KIRProofs.InlineAndAliasLoweringPlans

namespace ParserProofs.Tests.ConsolePrintPrimitiveCases

open ParserProofs.ConsolePrintPrimitive

example : infer 3 0 #[(1, .call "kk_unbox_char"), (2, .call "kk_box_bool"),
    (0, .copy 2), (0, .copy 1), (1, .call "ordinary")] = some .char := by decide +kernel

example : infer 2 0 #[(0, .copy 1), (1, .call "kk_box_bool"),
    (0, .call "kk_box_long_nonnull")] = some .long := by decide +kernel

example : infer 2 0 #[(0, .call "kk_box_bool"), (0, .copy 1), (1, .copy 0)] = none := by
  decide +kernel

end ParserProofs.Tests.ConsolePrintPrimitiveCases
