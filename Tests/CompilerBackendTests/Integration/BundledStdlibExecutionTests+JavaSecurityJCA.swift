import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testJavaSecurityJCAContracts() throws {
        try compileAndRunKotlin(
            """
            import java.security.KeyPairGenerator
            import java.security.InvalidParameterException
            import java.security.NoSuchAlgorithmException
            import java.security.NoSuchProviderException
            import java.security.Provider
            import java.security.SignatureException
            import java.security.KeyStore
            import java.security.PublicKey
            import java.security.Signature
            import java.security.cert.Certificate

            fun main() {
                try {
                    KeyStore.getInstance("nope", "other")
                } catch (e: NoSuchProviderException) {
                    println(e.message)
                }
                try {
                    KeyPairGenerator.getInstance("nope", Provider("missing", 1.0, "test"))
                } catch (e: NoSuchProviderException) {
                    println(e.message)
                }
                println(KeyStore.getInstance("pkcs12", "kswiftk").type)
                val generator = KeyPairGenerator.getInstance("RSA")
                for (size in listOf(512, 1024)) {
                    try {
                        generator.initialize(size)
                        println("weak key size accepted")
                    } catch (e: InvalidParameterException) {
                        println("weak key size rejected")
                    }
                }
                try {
                    Signature.getInstance("SHA1withRSA")
                    println("weak signature accepted")
                } catch (e: NoSuchAlgorithmException) {
                    println("weak signature rejected")
                }
                generator.initialize(2048)
                val pair = generator.generateKeyPair()
                println(pair.getPrivate().algorithm)
                println(pair.getPrivate().format)
                println(pair.getPublic().format)

                val message = "KSwiftK JCA".encodeToByteArray()
                val signer = Signature.getInstance("SHA256withRSA", generator.provider)
                try {
                    signer.update(1.toByte())
                } catch (e: SignatureException) {
                    println(e.message)
                }
                signer.initSign(pair.getPrivate())
                signer.update(message)
                val signed = signer.sign()

                val verifier = Signature.getInstance("SHA256withRSA")
                verifier.initVerify(pair.getPublic())
                verifier.update(message)
                println(verifier.verify(signed))
                verifier.initVerify(pair.getPublic())
                verifier.update(message[0])
                verifier.update(message, 1, 0)
                verifier.update(message, 1, message.size - 1)
                println(verifier.verify(signed))
                verifier.initVerify(pair.getPublic())
                verifier.update("different".encodeToByteArray())
                println(verifier.verify(signed))

                val keyStore = KeyStore.getInstance("PKCS12")
                keyStore.load(null, null)
                val certificate = object : Certificate("X.509") {
                    override val encoded: ByteArray = byteArrayOf(1)
                    override val publicKey: PublicKey = pair.getPublic()
                }
                keyStore.setKeyEntry("jwt", pair.getPrivate(), charArrayOf('p'), arrayOf(certificate))
                println(keyStore.size())
                println(keyStore.containsAlias("JWT"))
                println(keyStore.getKey("Jwt", charArrayOf('p'))!!.algorithm)
                println(keyStore.getCertificateChain("jwt")!!.size)
                println(keyStore.aliases().nextElement())
            }
            """,
            expectedOutput: """
            other
            missing
            pkcs12
            weak key size rejected
            weak key size rejected
            weak signature rejected
            RSA
            PKCS#8
            X.509
            Signature is not initialized
            true
            true
            false
            1
            true
            RSA
            1
            jwt

            """
        )
    }

    @Test
    func testJavaSecurityPKCS12StoreRoundTrip() throws {
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/java_security_jca.p12")
        let fixtureBase64 = try Data(contentsOf: fixtureURL).base64EncodedString()
        try compileAndRunKotlin(
            """
            import java.io.ByteArrayInputStream
            import java.io.ByteArrayOutputStream
            import java.security.KeyStore
            import java.util.Base64

            fun main() {
                val password = charArrayOf('s', 't', 'o', 'r', 'e', 'p', 'a', 's', 's')
                val fixture = Base64.getDecoder().decode("\(fixtureBase64)")
                val source = KeyStore.getInstance("PKCS12")
                source.load(ByteArrayInputStream(fixture), password)
                println(source.aliases().nextElement())
                println(source.getKey("JCA-FIXTURE", password)!!.algorithm)
                println(source.getCertificateChain("jca-fixture")!!.size)

                val encoded = ByteArrayOutputStream()
                source.store(encoded, password)
                val restored = KeyStore.getInstance("PKCS12")
                restored.load(ByteArrayInputStream(encoded.toByteArray()), password)
                println(restored.aliases().nextElement())
                println(restored.size())
                println(restored.getKey("jca-fixture", password)!!.algorithm)
                println(restored.getCertificateChain("jca-fixture")!!.size)
            }
            """,
            expectedOutput: "jca-fixture\nRSA\n1\njca-fixture\n1\nRSA\n1\n",
            moduleName: "KUU4438JavaSecurityPKCS12"
        )
    }
}
