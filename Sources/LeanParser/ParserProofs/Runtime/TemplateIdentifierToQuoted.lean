import ParserProofs.StringLexicalPlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace TemplateIdentifier.FFI

@[extern "kswiftk_lean_template_scalar_at"]
opaque scalarAt (context index : USize) : UInt32

@[export kswiftk_lean_template_identifier_scan]
def scanName (context count : USize) : USize :=
  (scan (fun index => scalarAt context index.toUSize) count.toNat 0 true).toUSize

@[export kswiftk_lean_template_identifier_scalar_width]
def scalarWidth (scalar : UInt32) (isStart : Bool) : USize :=
  (acceptedWidth scalar isStart).toUSize

end TemplateIdentifier.FFI
end

section
namespace ParserProofs.Runtime.TemplateQuotedLiteral

@[extern "kswiftk_lean_template_quoted_literal_byte_at"]
opaque byteAt (buffer index : USize) : UInt8

@[export kswiftk_lean_skip_template_quoted_literal]
def scan (buffer count start : USize) : USize :=
  (ParserProofs.TemplateQuotedLiteral.scan
    (fun index => byteAt buffer index.toUSize) count.toNat start.toNat).toUSize

end ParserProofs.Runtime.TemplateQuotedLiteral
end
