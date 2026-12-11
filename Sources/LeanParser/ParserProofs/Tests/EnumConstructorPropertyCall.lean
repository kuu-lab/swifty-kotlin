import ParserProofs.EnumConstructorPropertyCall

namespace ParserProofs.Tests.EnumConstructorPropertyCall

open ParserProofs.EnumConstructorPropertyCall

private def getterCall (id property : String) : List UInt8 :=
  asciiBytes ("$enumConstructorProperty$" ++ id ++ "$" ++ property)

example : parsePlaceholder (getterCall "2147483647" "value") 1 true =
    some ⟨.getter, 2147483647, asciiBytes "value"⟩ := by native_decide
example : parsePlaceholder (getterCall "-2147483648" "value") 1 true =
    some ⟨.getter, 2147483648, asciiBytes "value"⟩ := by native_decide
example : parsePlaceholder (getterCall "2147483648" "value") 1 true = none := by native_decide
example : parsePlaceholder (getterCall "-2147483649" "value") 1 true = none := by native_decide
example : parsePlaceholder (getterCall "7" "") 1 true = none := by native_decide
example : parsePlaceholder (asciiBytes "$enumConstructorProperty$7") 1 true = none := by native_decide
example : parsePlaceholder (getterCall "7" "a$b$c") 1 true =
    some ⟨.getter, 7, asciiBytes "a$b$c"⟩ := by native_decide
example : parsePlaceholder (getterCall "7" "value") 2 true = none := by native_decide
example : parsePlaceholder (getterCall "7" "value") 1 false = none := by native_decide
example : planRewrite .getter true true false false 20 4 1 = ⟨true, false, 4⟩ := by native_decide
example : planRewrite .setter true true false true 20 4 1 = ⟨true, false, 1⟩ := by native_decide
example : planRewrite .getter true true true false 20 4 1 = ⟨true, true, 0⟩ := by native_decide
example : planRewrite .getter false true false false 20 4 1 = ⟨false, false, 0⟩ := by native_decide
example : planRewrite .getter true false false false 20 4 1 = ⟨false, false, 0⟩ := by native_decide

end ParserProofs.Tests.EnumConstructorPropertyCall
