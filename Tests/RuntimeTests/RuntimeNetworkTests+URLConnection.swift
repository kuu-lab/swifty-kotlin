import Dispatch
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Runtime
import Testing

extension RuntimeNetworkTests {
    @Test
    func fileURLRequiresRegularFileAndPreservesReadsAndEOF() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("regular file")
        let payload = Array([65, 0, 255].prefix(min(3, defaultMaxResponseBodyBytes)))
        try Data(payload.map { UInt8($0) }).write(to: file)
        let link = root.appendingPathComponent("regular link")
        try fm.createSymbolicLink(at: link, withDestinationURL: file)
        for url in [file, link] {
            var thrown = 0
            let raw = runtimeString(url.absoluteString)
            let connection = __kk_net_url_connection_new(raw)
            __kk_net_url_connection_connect(connection, runtimeString(""), 0, 0, &thrown)
            #expect(thrown == 0)
            #expect(__kk_net_url_connection_header_long(connection, runtimeString("content-length")) == payload.count)
            let stream = __kk_net_url_connection_input_stream(connection, &thrown)
            #expect(stream != 0 && thrown == 0)
            for byte in payload {
                #expect(__kk_input_stream_read(stream, &thrown) == byte)
                #expect(thrown == 0)
            }
            #expect(__kk_input_stream_read(stream, &thrown) == -1)
            #expect(thrown == 0)
        }

        // /dev/null is a harmless non-regular file even if the check regresses.
        for url in [root, URL(fileURLWithPath: "/dev/null")] {
            var thrown = 0
            #expect(__kk_net_url_open_stream(runtimeString(url.absoluteString), &thrown) == 0)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "java.io.IOException")
            #expect(runtimeThrowableBox(from: thrown)?.message?.contains("regular file") == true)
        }
    }

    @Test
    func fileURLAndURLConnectionRequestBodyRejectOverLimit() throws {
        let limit = defaultMaxResponseBodyBytes
        // Avoid allocating a custom, unusually large environment limit in this test.
        guard limit <= 10 * 1024 * 1024 else { return }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let exact = root.appendingPathComponent("exact")
        let oversized = root.appendingPathComponent("oversized")
        for (url, size) in [(exact, limit), (oversized, limit + 1)] {
            try Data().write(to: url)
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.truncate(atOffset: UInt64(size))
        }
        var thrown = 0
        let stream = __kk_net_url_open_stream(runtimeString(exact.absoluteString), &thrown)
        #expect(stream != 0 && thrown == 0)
        #expect(__kk_input_stream_skip(stream, limit, &thrown) == limit)
        #expect(__kk_input_stream_read(stream, &thrown) == -1)
        #expect(thrown == 0)
        #expect(__kk_net_url_open_stream(runtimeString(oversized.absoluteString), &thrown) == 0)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "java.io.IOException")
        #expect(runtimeThrowableBox(from: thrown)?.message?.contains("size exceeds limit") == true)

        let connection = __kk_net_url_connection_new(runtimeString("http://localhost/"))
        let outputRaw = __kk_net_url_connection_output_stream(connection, &thrown)
        #expect(thrown == 0)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: outputRaw))
        let output = try #require(tryCast(pointer, to: RuntimeOutputStreamBox.self))
        // Fill incrementally, then reject an actual ABI write without adding bytes.
        let first = limit / 2
        try output.write(Data(repeating: 65, count: first))
        try output.write(Data(repeating: 66, count: limit - first))
        let single = RuntimeArrayBox(length: 1)
        single.elements = [67]
        let singleRaw = registerRuntimeObject(single)
        _ = __kk_output_stream_write_range(outputRaw, singleRaw, 0, 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "java.io.IOException")
        #expect(runtimeThrowableBox(from: thrown)?.message?.contains("size exceeds limit") == true)
        // A zero-byte write still succeeds: the failed write did not extend the buffer.
        try output.write(Data())
    }

    @Test
    func urlConnectionHonorsRedirectPolicy() throws {
        let server = try HTTPTestServer()
        defer { server.stop() }
        let emptyHeaders = registerRuntimeObject(RuntimeArrayBox(length: 0))
        let url = runtimeString("http://127.0.0.1:\(server.port)/redirect")

        for (follow, expected) in [(0, 302), (1, 200)] {
            var thrown = 0
            let connection = __kk_net_url_connection_new(url)
            __kk_net_url_connection_connect_with_headers(connection, emptyHeaders, follow, 0, 0, &thrown)
            #expect(thrown == 0)
            #expect(__kk_net_url_connection_response_code(connection) == expected)
        }
    }

    @Test
    func urlConnectionValidatesEachStructuredHeader() throws {
        let headers = try #require(javaNetRequestHeaders([runtimeString("X-Test"), runtimeString("section: value")]))
        #expect(headers.count == 1)
        #expect(headers.first?.0 == "X-Test")
        #expect(headers.first?.1 == "section: value")
        #expect(javaNetRequestHeaders([runtimeString("Missing-Value")]) == nil)
        #expect(javaNetRequestHeaders([runtimeString("Invalid Name"), runtimeString("value")]) == nil)
        #expect(javaNetRequestHeaders([runtimeString("X-Test"), runtimeString("invalid\nvalue")]) == nil)

        let invalid = RuntimeArrayBox(length: 1)
        invalid.elements = [runtimeString("Missing-Value")]
        let connection = __kk_net_url_connection_new(runtimeString("http://localhost/"))
        var thrown = 0
        __kk_net_url_connection_connect_with_headers(connection, registerRuntimeObject(invalid), 0, 0, 0, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.message == "Invalid HTTP request header")
        __kk_net_url_connection_connect(connection, runtimeString("legacy value"), 0, 0, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.message == "URLConnection headers require a current runtime binding")
    }

    @Test
    func urlConnectionResponseBuffersOnlyUpToTheLimit() throws {
        let server = try HTTPTestServer()
        defer { server.stop() }
        for route in ["/exact", "/chunked-oversize", "/sized-101"] {
            let delegate = RuntimeHTTPSessionDelegate(
                followRedirects: false, trustedRedirectOrigins: [], maxResponseBodyBytes: 100,
                captureBytes: true
            )
            let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            let url = try #require(URL(string: "http://127.0.0.1:\(server.port)\(route)"))
            session.dataTask(with: url).resume()
            let result = try #require(delegate.waitForBytes(until: .now() + 5))
            if route == "/exact" {
                #expect(result.error == nil)
                #expect(result.body == Data(repeating: 65, count: 100))
            } else {
                #expect((result.error as NSError?)?.domain == "RuntimeNetwork", "\(route)")
                #expect(result.error?.localizedDescription.contains("size exceeds limit") == true)
                #expect(result.body.count <= 100)
                if route == "/sized-101" { #expect(result.body.isEmpty) }
            }
        }
        if defaultMaxResponseBodyBytes <= 10 * 1024 * 1024 {
            var thrown = 0
            let url = runtimeString("http://127.0.0.1:\(server.port)/sized-\(defaultMaxResponseBodyBytes + 1)")
            #expect(__kk_net_url_open_stream(url, &thrown) == 0)
            #expect(runtimeThrowableBox(from: thrown)?.message?.contains("size exceeds limit") == true)
        }
    }
}

@Suite
struct RuntimeJavaNetCStringTests {
    @Test func decodesNULTerminatedUTF8Buffer() {
        let bytes = Array("héllo".utf8)
        var buffer = bytes.map { CChar(bitPattern: $0) }
        buffer += [0, 1, 2]
        #expect(javaNetUTF8String(fromCString: buffer) == "héllo")
    }

    @Test func decodesFullBufferWithoutNUL() {
        let buffer = Array("loopback".utf8).map { CChar(bitPattern: $0) }
        #expect(javaNetUTF8String(fromCString: buffer) == "loopback")
    }

    @Test func stopsAtLeadingNUL() {
        #expect(javaNetUTF8String(fromCString: [0, 1, 2]) == "")
    }
}
