import ParserProofs.LayoutKeySlots

namespace ParserProofs.Tests.LayoutKeySlots

open ParserProofs.LayoutKeySlots

private def inputOf (text : String) : ParserProofs.JSONRPCFrame.ByteInput :=
  let bytes := text.toUTF8
  ⟨bytes.size, fun index => bytes[index]!⟩

private def parse (text : String) (separator : UInt8 := 0x2C) : KeySlotPlan :=
  parseKeySlots (inputOf text) separator

example : parse "" = ⟨[], []⟩ := by native_decide
example : parse "a@1" = ⟨[⟨0, 1, false, 1⟩], []⟩ := by native_decide
example : parse "a@1,b@2" = ⟨[⟨0, 1, false, 1⟩, ⟨4, 5, false, 2⟩], []⟩ := by native_decide
example : parse "a@x@3" = ⟨[⟨0, 3, false, 3⟩], []⟩ := by native_decide
example : parse "a@-2" = ⟨[⟨0, 1, true, 2⟩], []⟩ := by native_decide
example : parse "a@+2" = ⟨[⟨0, 1, false, 2⟩], []⟩ := by native_decide
example : parse "a@-0" = ⟨[⟨0, 1, false, 0⟩], []⟩ := by native_decide
example : parse "a@9223372036854775807" = ⟨[⟨0, 1, false, 9223372036854775807⟩], []⟩ := by native_decide
example : parse "a@-9223372036854775808" = ⟨[⟨0, 1, true, 9223372036854775808⟩], []⟩ := by native_decide
example : parse "a@9223372036854775808" = ⟨[], [⟨0, 21, .integerConversion⟩]⟩ := by native_decide
example : parse "@1" = ⟨[], [⟨0, 2, .emptyKey⟩]⟩ := by native_decide
example : parse "@x" = ⟨[], [⟨0, 2, .integerConversion⟩]⟩ := by native_decide
example : parse "a@" = ⟨[], [⟨0, 2, .trailingAt⟩]⟩ := by native_decide
example : parse "a" = ⟨[], [⟨0, 1, .missingAt⟩]⟩ := by native_decide
example : parse "bad,a@2" = ⟨[⟨4, 5, false, 2⟩], [⟨0, 3, .missingAt⟩]⟩ := by native_decide
example : parse ",a@2,," = ⟨[⟨1, 2, false, 2⟩], []⟩ := by native_decide
example : parse " a@2\t" = ⟨[⟨1, 2, false, 2⟩], []⟩ := by native_decide
example : parse "\u200ba@4\u200b" = ⟨[⟨3, 4, false, 4⟩], []⟩ := by native_decide
example : parse "a@1|b@2" (separator := 0x7C) = ⟨[⟨0, 1, false, 1⟩, ⟨4, 5, false, 2⟩], []⟩ := by native_decide

theorem valid_order_and_recovery_instance :
    parse "bad,a@-2,b@x,c@3" =
      ⟨[⟨4, 5, true, 2⟩, ⟨13, 14, false, 3⟩],
        [⟨0, 3, .missingAt⟩, ⟨9, 12, .integerConversion⟩]⟩ := by
  native_decide

end ParserProofs.Tests.LayoutKeySlots
