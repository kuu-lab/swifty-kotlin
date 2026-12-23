import ParserProofs.StringTemplateLexing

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
