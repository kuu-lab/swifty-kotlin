import ParserProofs.TemplateQuotedLiteral

namespace ParserProofs.Runtime.TemplateQuotedLiteral

@[extern "kswiftk_lean_template_quoted_literal_byte_at"]
opaque byteAt (buffer index : USize) : UInt8

@[export kswiftk_lean_skip_template_quoted_literal]
def scan (buffer count start : USize) : USize :=
  (ParserProofs.TemplateQuotedLiteral.scan
    (fun index => byteAt buffer index.toUSize) count.toNat start.toNat).toUSize

end ParserProofs.Runtime.TemplateQuotedLiteral
