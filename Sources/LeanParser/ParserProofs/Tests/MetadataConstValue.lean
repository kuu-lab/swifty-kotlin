import ParserProofs.MetadataConstValue

namespace ParserProofs.Tests.MetadataConstValue

open ParserProofs.MetadataConstValue

private def rejects (encoded : String) : Bool := (decode encoded.toUTF8.data.toList).isNone

theorem rejects_noncanonical_bool (payload : List UInt8) (notFalse : payload ≠ [48])
    (notTrue : payload ≠ [49]) : decode (Tag.bool.prefix ++ payload) = none := by
  apply rejects_invalid_payload
  unfold decodePayload
  split <;> simp_all

example : rejects "z:1" = true := by decide
example : rejects "i:" = true := by decide
example : rejects "l:-9223372036854775809" = true := by decide
example : rejects "ul:18446744073709551616" = true := by decide
example : rejects "c:4294967296" = true := by decide
example : rejects "s:AA=" = true := by decide
example : rejects "s:AA==AAAA" = true := by decide
example : rejects "s:/w==" = true := by native_decide

end ParserProofs.Tests.MetadataConstValue
