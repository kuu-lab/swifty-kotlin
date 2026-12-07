import ParserProofs.ContentAddressedEntryHeader

namespace ParserProofs.Runtime.ContentAddressedEntryHeader

open ParserProofs.ContentAddressedEntryHeader

@[export kswiftk_lean_cas_compute_header_prefix_size]
def headerPrefixSize (size : USize) : USize :=
  min size headerSize.toUSize

@[export kswiftk_lean_cas_compute_payload_offset]
def payloadOffset (header : ByteArray) : USize :=
  if (scanHeader header.data.toList).isSome then headerSize.toUSize else 0

@[export kswiftk_lean_cas_compute_digest_match]
def digestMatches (header digest : ByteArray) : Bool :=
  matchesDigest header.data.toList digest.data.toList

@[export kswiftk_lean_cas_compute_header]
def headerBytes (digest : ByteArray) : ByteArray :=
  let bytes := digest.data.toList
  if validDigest bytes then ⟨(encodeHeader bytes).toArray⟩ else ByteArray.empty

end ParserProofs.Runtime.ContentAddressedEntryHeader
