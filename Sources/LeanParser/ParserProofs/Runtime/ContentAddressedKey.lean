import ParserProofs.ContentAddressedKey

namespace ParserProofs.Runtime.ContentAddressedKey

@[export kswiftk_lean_content_addressed_key_encode]
def encode (parts : Array ByteArray) : ByteArray :=
  ParserProofs.ContentAddressedKey.encode parts

end ParserProofs.Runtime.ContentAddressedKey
