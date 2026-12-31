@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test func testTranslatedRasterFillAndClear() throws {
        let source = """
        import java.awt.Color
        import java.awt.image.BufferedImage

        fun main() {
            val image = BufferedImage(4, 3, BufferedImage.TYPE_INT_ARGB)
            val g = image.createGraphics()
            g.setColor(Color(0.5f, 0.25f, 1f))
            g.translate(1, 0)
            g.fillRect(-2, 0, 4, 2)
            g.clearRect(0, 1, 1, 5)
            g.dispose()
            for (y in 0 until 3) println((0 until 4).map { image.getRGB(it, y) })
            try {
                image.getRGB(4, 0)
            } catch (e: ArrayIndexOutOfBoundsException) {
                println(e.message)
            }
            println(Color(10, 0, 255, 7).darker().rgb)
            println(Color(0.1f, 0.2f, 0.3f).alpha)
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "AWTRaster",
            expected: """
            [-8371969, -8371969, -8371969, 0]
            [-8371969, 0, -8371969, 0]
            [0, 0, 0, 0]
            Coordinate out of bounds!
            117899442
            255

            """,
            expectEmptyStderr: true,
            optLevel: .O0,
            stdlibLibraryPath: try Self.buildStdlibArtifact(),
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
