import Testing

extension BundledStdlibExecutionTests {
    @Test
    func samWrapperBoundClassLiteralsShareClassIdentity() throws {
        try compileAndRunKotlin(
            """
            fun interface SAM { fun run() }
            fun interface Other { fun go() }

            fun target(): Unit {}

            fun main() {
                val class1 = (SAM({}) as Any)::class
                val class2 = (SAM({}) as Any)::class
                println(class1 == class2)
                println(class1.simpleName)
                val f = { }
                println((SAM(f) as Any)::class == class1)
                println((SAM(::target) as Any)::class == class1)
                var x = 1
                println((SAM({ x += 1 }) as Any)::class == class1)
                println((Other({}) as Any)::class == class1)
                println(class1 == SAM::class)
                println((SAM({}) as Any) is SAM)
            }
            """,
            expectedOutput: "true\nkk_sam_wrapper_class$SAM\ntrue\ntrue\ntrue\nfalse\nfalse\ntrue\n",
            moduleName: "KUU3227SamWrapperClassIdentity",
            allowDefaultStdlibLibrary: true
        )
    }

}
