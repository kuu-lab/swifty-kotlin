@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.AndroidXMLAttributeOrder")
struct AndroidXMLAttributeOrderTests {
    @Test
    func parsingUsesTheAttributeOrderWhenSerializing() throws {
        let root = try AndroidXMLElement.parse(Data("""
            <manifest z="last" package="pkg" xmlns\u{0345}="ordinary" xmlns:android="ns" a="first">
              <application z="last" android:name=".App" android:name2="ordinary" />
              <empty />
              <single attr="value" />
            </manifest>
            """.utf8))
        #expect(root.serialized() == """
            <?xml version="1.0" encoding="utf-8"?>
            <manifest xmlns:android="ns" package="pkg" a="first" xmlns\u{0345}="ordinary" z="last">
                <application android:name=".App" android:name2="ordinary" z="last" />
                <empty />
                <single attr="value" />
            </manifest>

            """)
    }
}
