import Dispatch
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Runtime
import Testing

extension RuntimeNetworkTests {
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
