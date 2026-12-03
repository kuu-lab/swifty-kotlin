import ParserProofs.MangledTypeParameterIDs

namespace ParserProofs.Tests.MangledTypeParameterIDs

open ParserProofs.MangledTypeParameterIDs

private def bytes (text : String) : List UInt8 := text.toUTF8.toList
private def canonical (text : String) : String := String.fromUTF8! (canonicalizeBytes (bytes text)).toByteArray

example : canonical "" = "" := by native_decide
example : canonical "T0" = "T0" := by native_decide
example : canonical "T1/T2/T1" = "T0/T1/T0" := by native_decide
example : canonical "T-2,T2,T-2" = "T0,T1,T0" := by native_decide
example : canonical "T01,T1,T01" = "T0,T1,T0" := by native_decide
example : canonical "T" = "T" := by native_decide
example : canonical "T-" = "T-" := by native_decide
example : canonical "name9T12xT12" = "name9T0xT0" := by native_decide
example : canonical "TT7" = "TT0" := by native_decide

theorem repeated_idempotent_instance :
    canonicalizeBytes (canonicalizeBytes (bytes "T9,T-3,T01,T9")) =
      canonicalizeBytes (bytes "T9,T-3,T01,T9") := by
  native_decide

theorem untouched_bytes_order_instance :
    canonical "abcT7defT7ghi" = "abcT0defT0ghi" := by
  native_decide

end ParserProofs.Tests.MangledTypeParameterIDs
