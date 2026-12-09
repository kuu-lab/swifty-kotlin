import ParserProofs.ImportedNominalLayoutValidation

namespace ParserProofs.Tests.ImportedNominalLayoutValidation

open ParserProofs.ImportedNominalLayoutValidation
open ParserProofs.JSONRPCFrame (ByteInput)

private def dimension (value : String) (maximum : Nat := 1000000) : Bool :=
  let bytes := ByteInput.ofArray value.toUTF8
  validIndex bytes 0 bytes.size maximum

private def slots (value : String) (allowsV2 : Bool := false) (maximum : Nat := 1000000) : Bool :=
  validateSlots (ByteInput.ofArray value.toUTF8) allowsV2 maximum

example : dimension "+1000000" = true := by native_decide
example : dimension "-0" = true := by native_decide
example : dimension "1000001" = false := by native_decide
example : dimension "9223372036854775808" = false := by native_decide
example : dimension "-1" = false := by native_decide
example : dimension "" = false := by native_decide

example : slots ",missing,@-0,,earlier@bad@1000000," = true := by native_decide
example : slots "earlier@1000000@1000001" = false := by native_decide
example : slots "a@1,b@" = false := by native_decide
example : slots ",a,,b," false 2 = true := by native_decide
example : slots ",a,,b,c," false 2 = false := by native_decide
example : slots "v2:|a|b||c" true 2 = false := by native_decide
example : slots "v2:||" true 0 = true := by native_decide
example : slots "v2:a#F2<I,I>@1|b@+2" true = true := by native_decide
example : slots "v2:a@-1|b@2" true = false := by native_decide
example : slots "v2:a@-1|b@2" false = true := by native_decide

end ParserProofs.Tests.ImportedNominalLayoutValidation
