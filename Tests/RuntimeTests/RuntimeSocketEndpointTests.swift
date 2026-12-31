@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeSocketEndpointTests {
    @Test func loopbackClientAndAcceptedSocketReportEachOthersEndpoints() throws {
        let host = runtimeMakeStringRaw("127.0.0.1")
        let server = __kk_net_server_socket_create()
        defer { __kk_net_server_socket_close(server) }
        var thrown = 0
        __kk_net_server_socket_bind(server, host, 0, 1, &thrown)
        try #require(thrown == 0)
        let port = __kk_net_server_socket_local_port(server)
        try #require(port > 0)
        #expect(runtimeStringFromRaw(__kk_net_server_socket_local_address(server)) == "127.0.0.1")
        __kk_net_server_socket_set_timeout(server, 3000)
        __kk_net_server_socket_set_reuse_address(server, 1)
        #expect(__kk_net_server_socket_get_reuse_address(server) != 0)
        let client = __kk_net_socket_create()
        defer { __kk_net_socket_close(client) }
        __kk_net_socket_bind(client, host, 0, &thrown)
        try #require(thrown == 0)
        let clientPort = __kk_net_socket_local_port(client)
        try #require(clientPort > 0)
        __kk_net_socket_connect(client, host, port, 3000, &thrown)
        try #require(thrown == 0)
        let accepted = __kk_net_server_socket_accept(server, &thrown)
        try #require(thrown == 0)
        defer { __kk_net_socket_close(accepted) }
        #expect(__kk_net_socket_remote_port(client) == port)
        #expect(__kk_net_socket_local_port(accepted) == port)
        #expect(__kk_net_socket_remote_port(accepted) == clientPort)
        for socket in [client, accepted] {
            #expect(runtimeStringFromRaw(__kk_net_socket_remote_address(socket)) == "127.0.0.1")
            #expect(runtimeStringFromRaw(__kk_net_socket_local_address(socket)) == "127.0.0.1")
        }
    }

    @Test func timeoutBooleanBufferAndUnknownOptions() {
        let socket = __kk_net_socket_create()
        defer { __kk_net_socket_close(socket) }
        __kk_net_socket_set_option(socket, 0, 1000)
        #expect(__kk_net_socket_get_option(socket, 0) == 1000)
        for option in [1, 2, 3] {
            __kk_net_socket_set_option(socket, option, 1)
            #expect(__kk_net_socket_get_option(socket, option) != 0)
            __kk_net_socket_set_option(socket, option, 0)
            #expect(__kk_net_socket_get_option(socket, option) == 0)
        }
        for option in [4, 5] {
            __kk_net_socket_set_option(socket, option, 8192)
            #expect(__kk_net_socket_get_option(socket, option) > 0)
        }
        __kk_net_socket_set_option(socket, -1, 42)
        #expect(__kk_net_socket_get_option(socket, -1) == 0)
    }
}
