import ParserProofs.SemaLookupImport

namespace ParserProofs.Tests.ImportedNominalLayoutValidation

open ParserProofs.ImportedNominalLayoutValidation
open ParserProofs.JSONRPCFrame (ByteInput)

private def dimension (value : String) (maximum : Nat := 1000000) : Bool :=
  let bytes := ByteInput.ofArray value.toUTF8
  validIndex bytes 0 bytes.size maximum

private def slots (value : String) (allowsV2 : Bool := false) (maximum : Nat := 1000000) : Bool :=
  validateSlots (ByteInput.ofArray value.toUTF8) allowsV2 maximum

example : dimension "+1000000" = true := by decide
example : dimension "-0" = true := by decide
example : dimension "1000001" = false := by decide
example : dimension "9223372036854775808" = false := by decide
example : dimension "-1" = false := by decide
example : dimension "" = false := by decide

example : slots ",missing,@-0,,earlier@bad@1000000," = true := by decide
example : slots "earlier@1000000@1000001" = false := by decide
example : slots "a@1,b@" = false := by decide
example : slots ",a,,b," false 2 = true := by decide
example : slots ",a,,b,c," false 2 = false := by decide
example : slots "v2:|a|b||c" true 2 = false := by decide
example : slots "v2:||" true 0 = true := by decide
example : slots "v2:a#F2<I,I>@1|b@+2" true = true := by decide
example : slots "v2:a@-1|b@2" true = false := by decide
example : slots "v2:a@-1|b@2" false = true := by decide

end ParserProofs.Tests.ImportedNominalLayoutValidation
