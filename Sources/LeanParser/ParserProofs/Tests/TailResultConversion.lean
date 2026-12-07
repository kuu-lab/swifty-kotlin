import ParserProofs.Runtime.TailResultConversion

namespace ParserProofs.Tests.TailResultConversion

open ParserProofs.TailResultConversion

private def nameBytes (name : String) : List UInt8 := name.toUTF8.toList

example : isTailResultConversionCallee (nameBytes "kk_op_cast_static") = true := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_unbox_int_static") = true := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_box_long_nonnull") = true := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_int_narrow_tagged") = true := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_long_narrow_tagged") = true := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_boxer") = true := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_op_cas") = false := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_unbo") = false := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_bo") = false := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_int_narro") = false := by
  native_decide

example : isTailResultConversionCallee (nameBytes "kk_long_narro") = false := by
  native_decide

example : isTailResultConversionCallee (nameBytes "ukk_box_int") = false := by
  native_decide

end ParserProofs.Tests.TailResultConversion
