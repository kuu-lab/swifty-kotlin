import ParserProofs.WindowedTransformBridgePlan

namespace ParserProofs.Tests.WindowedTransformBridgePlan

open ParserProofs

example : planWindowedTransformBridge #[false, true] =
    some ⟨1, none, none, none⟩ := by decide

example : planWindowedTransformBridge #[false, true, false, true, false] =
    some ⟨3, some 1, some 2, some 4⟩ := by decide

example : planWindowedTransformBridge #[false, false, true] =
    some ⟨2, some 1, none, none⟩ := by decide

example : planWindowedTransformBridge #[false, false] = none := by decide

example : planWindowedTransformBridge #[true, false] = none := by decide

example : planWindowedTransformBridge #[false, false, false, false, true] = none := by decide

end ParserProofs.Tests.WindowedTransformBridgePlan
