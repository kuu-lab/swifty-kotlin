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
            }
            """,
            expectedOutput: "302\n200\n65\n",
            moduleName: "URLConnectionHeaders",
            allowDefaultStdlibLibrary: false
        )
    }
}
