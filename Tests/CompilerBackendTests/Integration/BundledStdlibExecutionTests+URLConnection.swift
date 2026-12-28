import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func urlConnectionUsesStructuredHeadersAndSnapshotsRedirectDefault() throws {
        let server = Process()
        let output = Pipe()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.arguments = ["python3", "-u", "-c", """
            from http.server import BaseHTTPRequestHandler, HTTPServer

            class Handler(BaseHTTPRequestHandler):
                def do_GET(self):
                    if self.path == "/redirect":
                        self.send_response(302)
                        self.send_header("Location", "/body")
                        self.end_headers()
                        return
                    if self.path == "/error":
                        body = b"E"
                        self.send_response(500)
                    else:
                        body = b"A" if self.headers.get("X-Test") == "section: value" else b"B"
                        self.send_response(200)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)

                def log_message(self, *args):
                    pass

            with HTTPServer(("127.0.0.1", 0), Handler) as server:
                print(server.server_address[1], flush=True)
                server.serve_forever()
            """]
        server.standardOutput = output
        try server.run()
        defer {
            if server.isRunning { server.terminate() }
            server.waitUntilExit()
        }
        let portText = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        let port = try #require(Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)))

        try compileAndRunKotlin(
            """
            import java.net.HttpURLConnection
            import java.net.URL

            private class ThrowingConnection(url: URL, private val failure: Throwable) : HttpURLConnection(url) {
                var connects = 0
                override fun connect() {
                    connects += 1
                    throw failure
                }
            }

            fun main() {
                val url = URL("http://127.0.0.1:\(port)/redirect")
                HttpURLConnection.setFollowRedirects(false)
                val blocked = HttpURLConnection(url)
                HttpURLConnection.setFollowRedirects(true)
                val followed = HttpURLConnection(url)
                followed.setRequestProperty("X-Test", "section: value")
                println(blocked.responseCode)
                println(followed.responseCode)
                val input = followed.getInputStream()
                println(input.read())
                input.close()

                val errorURL = URL("http://127.0.0.1:\(port)/error")
                val error = HttpURLConnection(errorURL)
                println(error.responseCode)
                try {
                    error.getInputStream()
                    println(false)
                } catch (e: java.io.IOException) {
                    println(e.message == "Server returned HTTP response code: 500 for URL: " + errorURL.toExternalForm())
                }
                val errorBody = error.getErrorStream()
                println(errorBody?.read())
                errorBody?.close()

                val marker = java.io.IOException("marker")
                val failing = ThrowingConnection(url, marker)
                try { failing.responseCode; println(false) } catch (e: Throwable) { println(e === marker) }
                try { failing.getInputStream(); println(false) } catch (e: Throwable) { println(e === marker) }
                println(failing.getErrorStream() == null)
                println(failing.connects)
            }
            """,
            expectedOutput: "302\n200\n65\n500\ntrue\n69\ntrue\ntrue\ntrue\n3\n",
            moduleName: "URLConnectionHeaders",
            allowDefaultStdlibLibrary: false
        )
    }
}
