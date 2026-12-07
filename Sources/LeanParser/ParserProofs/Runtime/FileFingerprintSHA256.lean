import ParserProofs.FileFingerprintSHA256

namespace ParserProofs.Runtime.FileFingerprintSHA256

@[extern "kswiftk_lean_file_sha256_read_byte"]
opaque readByte (context index : USize) : UInt8

@[extern "kswiftk_lean_file_sha256_read_word"]
opaque readWord (context index : USize) : UInt32

@[export kswiftk_lean_file_sha256_digest]
def digest (context count : USize) : ByteArray :=
  ParserProofs.FileFingerprintSHA256.digest (fun index => readWord context index.toUSize)
    (fun index => readByte context index.toUSize) count.toNat

end ParserProofs.Runtime.FileFingerprintSHA256
