import ParserProofs.Runtime.KIRCoreRuntime

namespace ParserProofs.Tests.TailResultConversion

open ParserProofs.TailResultConversion

private def nameBytes (name : String) : List UInt8 := name.toUTF8.toList

example : isTailResultConversionCallee (nameBytes "kk_op_cast_static") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_unbox_int_static") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_box_long_nonnull") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_int_narrow_tagged") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_long_narrow_tagged") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_boxer") = true := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_op_cas") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_unbo") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_bo") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_int_narro") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "kk_long_narro") = false := by
  decide +kernel

example : isTailResultConversionCallee (nameBytes "ukk_box_int") = false := by
  decide +kernel

end ParserProofs.Tests.TailResultConversion
