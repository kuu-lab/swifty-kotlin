import ParserProofs.TypeSAMSubtype

namespace ParserProofs.Tests.MangledTypeParameterIDs

open ParserProofs.MangledTypeParameterIDs

private def bytes (text : String) : List UInt8 := text.toUTF8.toList
private def canonical (text : String) : String := String.fromUTF8! (canonicalizeBytes (bytes text)).toByteArray

example : canonical "" = "" := by decide +kernel
example : canonical "T0" = "T0" := by decide +kernel
example : canonical "T1/T2/T1" = "T0/T1/T0" := by decide +kernel
example : canonical "T-2,T2,T-2" = "T0,T1,T0" := by decide +kernel
example : canonical "T01,T1,T01" = "T0,T1,T0" := by decide +kernel
example : canonical "T" = "T" := by decide +kernel
example : canonical "T-" = "T-" := by decide +kernel
example : canonical "name9T12xT12" = "name9T0xT0" := by decide +kernel
example : canonical "TT7" = "TT0" := by decide +kernel

theorem repeated_idempotent_instance :
    canonicalizeBytes (canonicalizeBytes (bytes "T9,T-3,T01,T9")) =
      canonicalizeBytes (bytes "T9,T-3,T01,T9") := by
  decide +kernel

theorem untouched_bytes_order_instance :
    canonical "abcT7defT7ghi" = "abcT0defT0ghi" := by
  decide +kernel

theorem non_ascii_bytes_preserved :
    canonicalizeBytes (bytes "e\u0301T-2éT-2型T９") = bytes "e\u0301T0éT0型T９" := by
  decide +kernel

theorem short_repeated_id_can_expand :
    canonical "T10,T11,T12,T13,T14,T15,T16,T17,T18,T19,T9,T9" =
      "T0,T1,T2,T3,T4,T5,T6,T7,T8,T9,T10,T10" := by
  decide +kernel

end ParserProofs.Tests.MangledTypeParameterIDs
