import ParserProofs.AndroidXMLEscape

namespace ParserProofs.Runtime.AndroidXMLEscapeFFI

@[export kswiftk_lean_android_xml_escape_compute]
def compute (input : ByteArray) : ByteArray :=
  ParserProofs.AndroidXMLEscape.escape input

end ParserProofs.Runtime.AndroidXMLEscapeFFI
