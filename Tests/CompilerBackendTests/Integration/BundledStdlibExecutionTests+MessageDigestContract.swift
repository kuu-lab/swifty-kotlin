import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testMessageDigestAlgorithmNameSpellings() throws {
        try compileAndRunKotlin(
            """
            import java.security.MessageDigest
            import java.security.NoSuchAlgorithmException

            // KUU-4315: bundled java.security.MessageDigest must accept exactly the
            // spellings the JDK's SUN provider registers for each digest — the service
            // name, its KnownOIDs aliases, and the "OID.<oid>" / bare "<oid>" forms,
            // matched case-insensitively — and reject dash-folding lookalikes such as
            // "SHA3256", "SHA-3-256", "S-H-A-256" and "MD-5" with
            // NoSuchAlgorithmException like the JDK.

            fun hex(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

            fun main() {
                // Spellings the JDK accepts for each bundled algorithm.
                val accepted = listOf(
                    // MD2 (OID 1.2.840.113549.2.2) and MD5 (OID 1.2.840.113549.2.5)
                    "MD2", "md2", "OID.1.2.840.113549.2.2", "1.2.840.113549.2.2",
                    "MD5", "md5", "OID.1.2.840.113549.2.5", "1.2.840.113549.2.5",
                    // SHA-1 service: aliases "SHA", "SHA-1", "SHA1" + OID 1.3.14.3.2.26
                    "SHA", "SHA-1", "SHA1", "sha", "sHa-1", "OID.1.3.14.3.2.26", "1.3.14.3.2.26",
                    // SHA-224/256/384/512 (NIST OIDs 2.16.840.1.101.3.4.2.4/.1/.2/.3)
                    "SHA-224", "SHA224", "sha224", "OID.2.16.840.1.101.3.4.2.4", "2.16.840.1.101.3.4.2.4",
                    "SHA-256", "SHA256", "sha256", "OID.2.16.840.1.101.3.4.2.1", "2.16.840.1.101.3.4.2.1",
                    "SHA-384", "SHA384", "OID.2.16.840.1.101.3.4.2.2", "2.16.840.1.101.3.4.2.2",
                    "SHA-512", "SHA512", "OID.2.16.840.1.101.3.4.2.3", "2.16.840.1.101.3.4.2.3",
                    // SHA-512/224 and SHA-512/256 truncation variants (OIDs .2.5/.2.6)
                    "SHA-512/224", "SHA512/224", "sha-512/224", "OID.2.16.840.1.101.3.4.2.5", "2.16.840.1.101.3.4.2.5",
                    "SHA-512/256", "SHA512/256", "OID.2.16.840.1.101.3.4.2.6", "2.16.840.1.101.3.4.2.6",
                    // SHA3 family (OIDs .2.7-.2.10): only the "SHA3-<bits>" spelling is registered
                    "SHA3-224", "sha3-224", "OID.2.16.840.1.101.3.4.2.7", "2.16.840.1.101.3.4.2.7",
                    "SHA3-256", "sha3-256", "OID.2.16.840.1.101.3.4.2.8", "2.16.840.1.101.3.4.2.8",
                    "SHA3-384", "OID.2.16.840.1.101.3.4.2.9", "2.16.840.1.101.3.4.2.9",
                    "SHA3-512", "OID.2.16.840.1.101.3.4.2.10", "2.16.840.1.101.3.4.2.10",
                    // SHAKE: "SHAKE128"/"SHAKE256" are aliases of the -256/-512 services
                    // (OIDs .2.11/.2.12)
                    "SHAKE128", "SHAKE128-256", "shake128-256", "OID.2.16.840.1.101.3.4.2.11", "2.16.840.1.101.3.4.2.11",
                    "SHAKE256", "SHAKE256-512", "OID.2.16.840.1.101.3.4.2.12", "2.16.840.1.101.3.4.2.12"
                )
                for (name in accepted) {
                    val md = MessageDigest.getInstance(name)
                    println("ok|" + name + "|" + md.algorithm + "|" + md.digestLength + "|" +
                        hex(md.digest("abc".encodeToByteArray())))
                }

                // Spellings the JDK rejects even though dash-folding would map them
                // onto a supported algorithm (or that are simply unregistered).
                val rejected = listOf(
                    "SHA3256", "SHA-3-256", "SHA-3-224", "S-H-A-256", "S-H-A", "SHA--256",
                    "SHA25-6", "SHA-25-6", "MD-5", "M-D-5", "MD-2", "MD 5",
                    "SHA-512-224", "SHA-512-256", "SHA512224", "SHA512256", "SHA-512224",
                    "SHA512/384", "SHA-512/384", "SHA512384",
                    "SHA3224", "SHA3384", "SHA3512", "SHA3_256", "SHA3 256", "SHA3",
                    "SHAKE-128", "SHAKE-256", "SHAKE128256", "SHAKE256512", "SHAKE128-512",
                    "SHAKE128-LEN", "SHA256withRSA", "SHA1withRSA", "HmacSHA256",
                    "Tiger", "Tiger/192", "RIPEMD160", "WHIRLPOOL",
                    "OID.MD5", "OID.SHA-256", "OID.SHA256",
                    "SHA-256 ", " SHA-256", "SHA256/", "", " "
                )
                for (name in rejected) {
                    try {
                        MessageDigest.getInstance(name)
                        println("BAD|" + name + "|NO-THROW")
                    } catch (e: NoSuchAlgorithmException) {
                        println("rej|" + name + "|" + e.message)
                    }
                }
            }
            """,
            expectedOutput: """
            ok|MD2|MD2|16|da853b0d3f88d99b30283a69e6ded6bb
            ok|md2|md2|16|da853b0d3f88d99b30283a69e6ded6bb
            ok|OID.1.2.840.113549.2.2|OID.1.2.840.113549.2.2|16|da853b0d3f88d99b30283a69e6ded6bb
            ok|1.2.840.113549.2.2|1.2.840.113549.2.2|16|da853b0d3f88d99b30283a69e6ded6bb
            ok|MD5|MD5|16|900150983cd24fb0d6963f7d28e17f72
            ok|md5|md5|16|900150983cd24fb0d6963f7d28e17f72
            ok|OID.1.2.840.113549.2.5|OID.1.2.840.113549.2.5|16|900150983cd24fb0d6963f7d28e17f72
            ok|1.2.840.113549.2.5|1.2.840.113549.2.5|16|900150983cd24fb0d6963f7d28e17f72
            ok|SHA|SHA|20|a9993e364706816aba3e25717850c26c9cd0d89d
            ok|SHA-1|SHA-1|20|a9993e364706816aba3e25717850c26c9cd0d89d
            ok|SHA1|SHA1|20|a9993e364706816aba3e25717850c26c9cd0d89d
            ok|sha|sha|20|a9993e364706816aba3e25717850c26c9cd0d89d
            ok|sHa-1|sHa-1|20|a9993e364706816aba3e25717850c26c9cd0d89d
            ok|OID.1.3.14.3.2.26|OID.1.3.14.3.2.26|20|a9993e364706816aba3e25717850c26c9cd0d89d
            ok|1.3.14.3.2.26|1.3.14.3.2.26|20|a9993e364706816aba3e25717850c26c9cd0d89d
            ok|SHA-224|SHA-224|28|23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7
            ok|SHA224|SHA224|28|23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7
            ok|sha224|sha224|28|23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7
            ok|OID.2.16.840.1.101.3.4.2.4|OID.2.16.840.1.101.3.4.2.4|28|23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7
            ok|2.16.840.1.101.3.4.2.4|2.16.840.1.101.3.4.2.4|28|23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7
            ok|SHA-256|SHA-256|32|ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            ok|SHA256|SHA256|32|ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            ok|sha256|sha256|32|ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            ok|OID.2.16.840.1.101.3.4.2.1|OID.2.16.840.1.101.3.4.2.1|32|ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            ok|2.16.840.1.101.3.4.2.1|2.16.840.1.101.3.4.2.1|32|ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            ok|SHA-384|SHA-384|48|cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7
            ok|SHA384|SHA384|48|cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7
            ok|OID.2.16.840.1.101.3.4.2.2|OID.2.16.840.1.101.3.4.2.2|48|cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7
            ok|2.16.840.1.101.3.4.2.2|2.16.840.1.101.3.4.2.2|48|cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7
            ok|SHA-512|SHA-512|64|ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f
            ok|SHA512|SHA512|64|ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f
            ok|OID.2.16.840.1.101.3.4.2.3|OID.2.16.840.1.101.3.4.2.3|64|ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f
            ok|2.16.840.1.101.3.4.2.3|2.16.840.1.101.3.4.2.3|64|ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f
            ok|SHA-512/224|SHA-512/224|28|4634270f707b6a54daae7530460842e20e37ed265ceee9a43e8924aa
            ok|SHA512/224|SHA512/224|28|4634270f707b6a54daae7530460842e20e37ed265ceee9a43e8924aa
            ok|sha-512/224|sha-512/224|28|4634270f707b6a54daae7530460842e20e37ed265ceee9a43e8924aa
            ok|OID.2.16.840.1.101.3.4.2.5|OID.2.16.840.1.101.3.4.2.5|28|4634270f707b6a54daae7530460842e20e37ed265ceee9a43e8924aa
            ok|2.16.840.1.101.3.4.2.5|2.16.840.1.101.3.4.2.5|28|4634270f707b6a54daae7530460842e20e37ed265ceee9a43e8924aa
            ok|SHA-512/256|SHA-512/256|32|53048e2681941ef99b2e29b76b4c7dabe4c2d0c634fc6d46e0e2f13107e7af23
            ok|SHA512/256|SHA512/256|32|53048e2681941ef99b2e29b76b4c7dabe4c2d0c634fc6d46e0e2f13107e7af23
            ok|OID.2.16.840.1.101.3.4.2.6|OID.2.16.840.1.101.3.4.2.6|32|53048e2681941ef99b2e29b76b4c7dabe4c2d0c634fc6d46e0e2f13107e7af23
            ok|2.16.840.1.101.3.4.2.6|2.16.840.1.101.3.4.2.6|32|53048e2681941ef99b2e29b76b4c7dabe4c2d0c634fc6d46e0e2f13107e7af23
            ok|SHA3-224|SHA3-224|28|e642824c3f8cf24ad09234ee7d3c766fc9a3a5168d0c94ad73b46fdf
            ok|sha3-224|sha3-224|28|e642824c3f8cf24ad09234ee7d3c766fc9a3a5168d0c94ad73b46fdf
            ok|OID.2.16.840.1.101.3.4.2.7|OID.2.16.840.1.101.3.4.2.7|28|e642824c3f8cf24ad09234ee7d3c766fc9a3a5168d0c94ad73b46fdf
            ok|2.16.840.1.101.3.4.2.7|2.16.840.1.101.3.4.2.7|28|e642824c3f8cf24ad09234ee7d3c766fc9a3a5168d0c94ad73b46fdf
            ok|SHA3-256|SHA3-256|32|3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532
            ok|sha3-256|sha3-256|32|3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532
            ok|OID.2.16.840.1.101.3.4.2.8|OID.2.16.840.1.101.3.4.2.8|32|3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532
            ok|2.16.840.1.101.3.4.2.8|2.16.840.1.101.3.4.2.8|32|3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532
            ok|SHA3-384|SHA3-384|48|ec01498288516fc926459f58e2c6ad8df9b473cb0fc08c2596da7cf0e49be4b298d88cea927ac7f539f1edf228376d25
            ok|OID.2.16.840.1.101.3.4.2.9|OID.2.16.840.1.101.3.4.2.9|48|ec01498288516fc926459f58e2c6ad8df9b473cb0fc08c2596da7cf0e49be4b298d88cea927ac7f539f1edf228376d25
            ok|2.16.840.1.101.3.4.2.9|2.16.840.1.101.3.4.2.9|48|ec01498288516fc926459f58e2c6ad8df9b473cb0fc08c2596da7cf0e49be4b298d88cea927ac7f539f1edf228376d25
            ok|SHA3-512|SHA3-512|64|b751850b1a57168a5693cd924b6b096e08f621827444f70d884f5d0240d2712e10e116e9192af3c91a7ec57647e3934057340b4cf408d5a56592f8274eec53f0
            ok|OID.2.16.840.1.101.3.4.2.10|OID.2.16.840.1.101.3.4.2.10|64|b751850b1a57168a5693cd924b6b096e08f621827444f70d884f5d0240d2712e10e116e9192af3c91a7ec57647e3934057340b4cf408d5a56592f8274eec53f0
            ok|2.16.840.1.101.3.4.2.10|2.16.840.1.101.3.4.2.10|64|b751850b1a57168a5693cd924b6b096e08f621827444f70d884f5d0240d2712e10e116e9192af3c91a7ec57647e3934057340b4cf408d5a56592f8274eec53f0
            ok|SHAKE128|SHAKE128|32|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            ok|SHAKE128-256|SHAKE128-256|32|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            ok|shake128-256|shake128-256|32|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            ok|OID.2.16.840.1.101.3.4.2.11|OID.2.16.840.1.101.3.4.2.11|32|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            ok|2.16.840.1.101.3.4.2.11|2.16.840.1.101.3.4.2.11|32|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            ok|SHAKE256|SHAKE256|64|483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4
            ok|SHAKE256-512|SHAKE256-512|64|483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4
            ok|OID.2.16.840.1.101.3.4.2.12|OID.2.16.840.1.101.3.4.2.12|64|483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4
            ok|2.16.840.1.101.3.4.2.12|2.16.840.1.101.3.4.2.12|64|483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4
            rej|SHA3256|SHA3256 MessageDigest not available
            rej|SHA-3-256|SHA-3-256 MessageDigest not available
            rej|SHA-3-224|SHA-3-224 MessageDigest not available
            rej|S-H-A-256|S-H-A-256 MessageDigest not available
            rej|S-H-A|S-H-A MessageDigest not available
            rej|SHA--256|SHA--256 MessageDigest not available
            rej|SHA25-6|SHA25-6 MessageDigest not available
            rej|SHA-25-6|SHA-25-6 MessageDigest not available
            rej|MD-5|MD-5 MessageDigest not available
            rej|M-D-5|M-D-5 MessageDigest not available
            rej|MD-2|MD-2 MessageDigest not available
            rej|MD 5|MD 5 MessageDigest not available
            rej|SHA-512-224|SHA-512-224 MessageDigest not available
            rej|SHA-512-256|SHA-512-256 MessageDigest not available
            rej|SHA512224|SHA512224 MessageDigest not available
            rej|SHA512256|SHA512256 MessageDigest not available
            rej|SHA-512224|SHA-512224 MessageDigest not available
            rej|SHA512/384|SHA512/384 MessageDigest not available
            rej|SHA-512/384|SHA-512/384 MessageDigest not available
            rej|SHA512384|SHA512384 MessageDigest not available
            rej|SHA3224|SHA3224 MessageDigest not available
            rej|SHA3384|SHA3384 MessageDigest not available
            rej|SHA3512|SHA3512 MessageDigest not available
            rej|SHA3_256|SHA3_256 MessageDigest not available
            rej|SHA3 256|SHA3 256 MessageDigest not available
            rej|SHA3|SHA3 MessageDigest not available
            rej|SHAKE-128|SHAKE-128 MessageDigest not available
            rej|SHAKE-256|SHAKE-256 MessageDigest not available
            rej|SHAKE128256|SHAKE128256 MessageDigest not available
            rej|SHAKE256512|SHAKE256512 MessageDigest not available
            rej|SHAKE128-512|SHAKE128-512 MessageDigest not available
            rej|SHAKE128-LEN|SHAKE128-LEN MessageDigest not available
            rej|SHA256withRSA|SHA256withRSA MessageDigest not available
            rej|SHA1withRSA|SHA1withRSA MessageDigest not available
            rej|HmacSHA256|HmacSHA256 MessageDigest not available
            rej|Tiger|Tiger MessageDigest not available
            rej|Tiger/192|Tiger/192 MessageDigest not available
            rej|RIPEMD160|RIPEMD160 MessageDigest not available
            rej|WHIRLPOOL|WHIRLPOOL MessageDigest not available
            rej|OID.MD5|OID.MD5 MessageDigest not available
            rej|OID.SHA-256|OID.SHA-256 MessageDigest not available
            rej|OID.SHA256|OID.SHA256 MessageDigest not available
            rej|SHA-256 |SHA-256  MessageDigest not available
            rej| SHA-256| SHA-256 MessageDigest not available
            rej|SHA256/|SHA256/ MessageDigest not available
            rej|| MessageDigest not available
            rej| |  MessageDigest not available

            """
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testMessageDigestShakeXofContract() throws {
        try compileAndRunKotlin(
            """
            import java.security.DigestException
            import java.security.MessageDigest
            import java.security.NoSuchAlgorithmException

            // KUU-4306: bundled java.security.MessageDigest accepts SHAKE128/SHAKE256
            // (plus the JDK's SHAKE128-256/SHAKE256-512 spellings). Pins JVM parity for
            // the fixed digestLength contract (32/64 bytes), canonical XOF vectors,
            // alias spellings, the JDK reset semantics (each digest() finalizes and the
            // next digest() restarts from an empty buffer — the JDK SHAKE providers do
            // not continue the XOF stream across digest() calls), digest(data) append
            // semantics, update() bounds checking, and the DigestException /
            // IllegalArgumentException / index-error split in digest(output, offset,
            // length).

            fun hex(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

            fun probeDigestOut(md: MessageDigest, out: ByteArray, offset: Int, length: Int): String = try {
                "ok|" + md.digest(out, offset, length)
            } catch (e: DigestException) {
                "DigestException"
            } catch (e: IllegalArgumentException) {
                "IllegalArgumentException"
            } catch (e: IndexOutOfBoundsException) {
                "IndexOutOfBounds"
            } catch (e: Exception) {
                "Exception"
            }

            fun probeUpdate(data: ByteArray, offset: Int, length: Int): String = try {
                MessageDigest.getInstance("SHAKE128").update(data, offset, length)
                "ok"
            } catch (e: IllegalArgumentException) {
                "IllegalArgumentException"
            } catch (e: IndexOutOfBoundsException) {
                "IndexOutOfBounds"
            } catch (e: Exception) {
                "Exception"
            }

            fun main() {
                // digestLength and canonical vectors for the empty and "abc" inputs.
                for (name in listOf("SHAKE128", "SHAKE256", "SHAKE128-256", "SHAKE256-512")) {
                    val md = MessageDigest.getInstance(name)
                    println(name + "|" + md.algorithm + "|" + md.digestLength + "|" +
                        hex(md.digest("".encodeToByteArray())) + "|" +
                        hex(md.digest("abc".encodeToByteArray())))
                }

                // Case-insensitive aliases; the requested spelling is echoed back.
                println(MessageDigest.getInstance("shake128").algorithm)
                println(MessageDigest.getInstance("Shake256").digestLength)
                println(hex(MessageDigest.getInstance("sHaKe128-256").digest("abc".encodeToByteArray())))
                println(hex(MessageDigest.getInstance("shake256-512").digest("abc".encodeToByteArray())))

                // JDK reset semantics: after digest() the buffered input is consumed, so
                // a following digest() computes over an empty message (the XOF stream
                // does not continue across digest() calls on the JDK).
                val cont = MessageDigest.getInstance("SHAKE128")
                cont.update("abc".encodeToByteArray())
                println("c1|" + hex(cont.digest()))
                println("c2|" + hex(cont.digest()))
                println("c3|" + hex(cont.digest()))

                // update() after digest() starts a fresh computation.
                val upd = MessageDigest.getInstance("SHAKE128")
                upd.update("abc".encodeToByteArray())
                println("u1|" + hex(upd.digest()))
                upd.update("def".encodeToByteArray())
                println("u2|" + hex(upd.digest()))

                // digest(data) appends to buffered input before finalizing.
                val app = MessageDigest.getInstance("SHAKE256")
                app.update("abc".encodeToByteArray())
                println("a1|" + hex(app.digest("def".encodeToByteArray())))
                println("a2|" + hex(app.digest("ghi".encodeToByteArray())))

                // reset() discards buffered input and any consumed state.
                val rst = MessageDigest.getInstance("SHAKE256")
                rst.update("abc".encodeToByteArray())
                rst.digest()
                rst.update("zzz".encodeToByteArray())
                rst.reset()
                rst.update("abc".encodeToByteArray())
                println("r|" + hex(rst.digest()))

                // Incremental updates: ranged form, single byte, and zero-length updates
                // (a no-op for in-range or negative offsets; a positive out-of-range
                // offset still fails the facade bounds check, as on the JDK).
                val inc = MessageDigest.getInstance("SHAKE128")
                inc.update("ab".encodeToByteArray())
                inc.update(byteArrayOf('c'.code.toByte()))
                val ranged = "def".encodeToByteArray()
                inc.update(ranged, 0, 3)
                inc.update(ranged, 1, 0)
                inc.update(ranged, -5, 0)
                println("i|" + hex(inc.digest()))

                // Inputs straddling the SHAKE128 rate (168 bytes) and SHAKE256 rate
                // (136 bytes) boundaries, plus a multi-block case.
                for (size in listOf(135, 136, 137, 167, 168, 169, 200)) {
                    val boundary = ByteArray(size) { (it * 7 + 3).toByte() }
                    println("b128|" + size + "|" + hex(MessageDigest.getInstance("SHAKE128").digest(boundary)))
                    println("b256|" + size + "|" + hex(MessageDigest.getInstance("SHAKE256").digest(boundary)))
                }

                // digest(output, offset, length): writes digestLength bytes at offset and
                // returns digestLength, even when length is larger.
                val out = ByteArray(100)
                val okMd = MessageDigest.getInstance("SHAKE128")
                okMd.update("abc".encodeToByteArray())
                println("o1|" + probeDigestOut(okMd, out, 5, 40) + "|" + hex(out))
                val okMd2 = MessageDigest.getInstance("SHAKE256")
                okMd2.update("abc".encodeToByteArray())
                println("o2|" + probeDigestOut(okMd2, out, 0, 64) + "|" + hex(out))
                val okMd3 = MessageDigest.getInstance("SHAKE128")
                okMd3.update("abc".encodeToByteArray())
                println("o3|" + probeDigestOut(okMd3, out, 68, 32))

                // digest(output, offset, length) failure split: the facade's
                // offset+length bounds check is IllegalArgumentException; a length below
                // digestLength or an out-of-range offset is DigestException. A failed
                // call does not consume the buffered input.
                for (args in listOf(intArrayOf(0, 10), intArrayOf(0, 31), intArrayOf(90, 20), intArrayOf(95, 10),
                    intArrayOf(-1, 32), intArrayOf(0, -1), intArrayOf(0, 0), intArrayOf(69, 32), intArrayOf(60, 40))) {
                    val md = MessageDigest.getInstance("SHAKE128")
                    md.update("abc".encodeToByteArray())
                    println("p|" + args[0] + "|" + args[1] + "|" + probeDigestOut(md, out, args[0], args[1]))
                }
                val afterFail = MessageDigest.getInstance("SHAKE128")
                afterFail.update("abc".encodeToByteArray())
                try {
                    afterFail.digest(out, 0, 10)
                } catch (e: DigestException) {
                }
                println("af|" + hex(afterFail.digest()))

                // update(data, offset, length) bounds: past-the-end is
                // IllegalArgumentException, negative offset/length is an index error,
                // and a zero length never throws for the offset alone.
                val three = byteArrayOf(1, 2, 3)
                println("ub|" + probeUpdate(three, 0, 5))
                println("ub|" + probeUpdate(three, 100, 0))
                println("ub|" + probeUpdate(three, -2, 2))
                println("ub|" + probeUpdate(three, 0, -1))
                println("ub|" + probeUpdate(three, -5, 0))
                println("ub|" + probeUpdate(three, 1, 2))

                // Spellings the JDK rejects even though they fold to a supported name.
                for (name in listOf("SHAKE-128", "SHAKE-256", "SHAKE", "SHAKE128 ", "SHAKE128256",
                    "SHAKE256-256", "SHAKE128-128", "SHA3-128", "Keccak-128")) {
                    try {
                        MessageDigest.getInstance(name)
                        println(name + "|NO-THROW")
                    } catch (e: NoSuchAlgorithmException) {
                        println(name + "|" + e.message)
                    }
                }
            }
            """,
            expectedOutput: """
            SHAKE128|SHAKE128|32|7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            SHAKE256|SHAKE256|64|46b9dd2b0ba88d13233b3feb743eeb243fcd52ea62b81b82b50c27646ed5762fd75dc4ddd8c0f200cb05019d67b592f6fc821c49479ab48640292eacb3b7c4be|483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4
            SHAKE128-256|SHAKE128-256|32|7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            SHAKE256-512|SHAKE256-512|64|46b9dd2b0ba88d13233b3feb743eeb243fcd52ea62b81b82b50c27646ed5762fd75dc4ddd8c0f200cb05019d67b592f6fc821c49479ab48640292eacb3b7c4be|483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4
            shake128
            64
            5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4
            c1|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            c2|7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26
            c3|7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26
            u1|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            u2|5260b7b37c61501cd3de7e796ca493ccdab62ca931eeef3eca3fdcb0f7ac34d2
            a1|81d5e45d095acf3c0decf25bcc63f6ee16c689b909b48040ad91c7c67dfe4e9fec910fa73b44e84541600b5a5736b7b0869c89b1e403e35e550158e09bdb7430
            a2|a3c6444dc7444bfaa6e755b58dd25fe265a1ee01735e2cf186e69ef6d36e58113d01e9437e7382c947e4d2d1238ee55549c2bf47ac417991790f4a0a1081bfb2
            r|483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4
            i|9428dbf9493c942630c0618d8a0983d518e828a7c0f4a39c2a54e013f64ebc12
            b128|135|c46af4f9a43a25a3f21d90f6a131ff3ed6944306e8c29a7c03f7e237e42c7e0c
            b256|135|0213fc98352f009fafdf8ee1ea36391485a85aa6f6c07a5cd81266d21eb17f9af3e3a6aa4a5e03793be3a4da4ba01c438b689164fc6bebb290eb372bfecd569d
            b128|136|c9b065cf999862c0c15d02ffa9450e5bf9b57d8457e3a366700de35043f450b4
            b256|136|c00f43811e5b4a38e14e3c06d8a5ce34115a19cd604ce5bac6c3823b76046d5c6b149f173bef3089dbfe66774f9723bc344ecbaa7e9674df4ceb8558811423c5
            b128|137|4bd0a672017e58746a1d4c98e2474ce03edf72679bb40f9613070cff215ae1b7
            b256|137|3c983983487bcbe74feba53b35bb1e05812379cb4116d9761f78d2ce3177866edc88e750bfaf43bd31ccd052078d97406fbfca21145c09c8d9bd1e81cd443e31
            b128|167|bb961bb015521037905f9baf69ce60dd3ba73f6ead09a559c8d8a85e10753bca
            b256|167|89a2450c9785e8a01d1baca6b7023479d3a0de33c757a9a584ec84714894c3b774b2960a6ae3a2f5f6e277b9b01f5b1a3ec0499d93b7d76d0b856e0d53fc1ad0
            b128|168|d4f73f3b6c4b72d05f45ed1f80b5774409f9cf336fc202bffa42ac38a6d3fbee
            b256|168|8e824d0df5f99be40bd0c4ee530e2b409a7c7713aba1ee96c56fb7f35729504e05dc6f8adb84b7e89d9b7de9c8e87f491c4c35e7d16173e4a986d26992d9c196
            b128|169|30454dd0f630ab1bb8fada554060d54012efdbb8e782d013f83a16af1282ca81
            b256|169|e76eaecce9983b4be8a8b9cd8b5a457e9b6995449ad142af68a83a0e171e52bb638feadda7d5732e1596f07e6a05e58b8668c23733ebf58ae88f783f6bbef4eb
            b128|200|243a1de243bd9dce318a217d75b1b026985c06b5de480fc6236143b663f7fe2c
            b256|200|cd24482e6e8eca556bce1cad6dfec6f4b53bac32f6a0eb0a99aaaf25018db3c1593cc1304b2e7b9075f18a93638530f3dfd52424a982cfa081bf49580bda2bd0
            o1|ok|32|00000000005881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
            o2|ok|64|483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e4000000000000000000000000000000000000000000000000000000000000000000000000
            o3|ok|32
            p|0|10|DigestException
            p|0|31|DigestException
            p|90|20|IllegalArgumentException
            p|95|10|IllegalArgumentException
            p|-1|32|DigestException
            p|0|-1|DigestException
            p|0|0|DigestException
            p|69|32|IllegalArgumentException
            p|60|40|ok|32
            af|5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc8
            ub|IllegalArgumentException
            ub|IllegalArgumentException
            ub|IndexOutOfBounds
            ub|IndexOutOfBounds
            ub|ok
            ub|ok
            SHAKE-128|SHAKE-128 MessageDigest not available
            SHAKE-256|SHAKE-256 MessageDigest not available
            SHAKE|SHAKE MessageDigest not available
            SHAKE128 |SHAKE128  MessageDigest not available
            SHAKE128256|SHAKE128256 MessageDigest not available
            SHAKE256-256|SHAKE256-256 MessageDigest not available
            SHAKE128-128|SHAKE128-128 MessageDigest not available
            SHA3-128|SHA3-128 MessageDigest not available
            Keccak-128|Keccak-128 MessageDigest not available

            """
        )
    }
}
