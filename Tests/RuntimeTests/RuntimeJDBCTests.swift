@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeJDBCTests {
    private func checkSQLException(_ thrown: inout Int, message: String? = nil) throws {
        let error = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(error.exceptionFQName == "java.sql.SQLException")
        if let message { #expect(error.message == message) }
        _ = runtimeReleaseObject(thrown)
        thrown = 0
    }

    @Test func updateQueryAndReusePreparedStatements() throws {
        var thrown = 0
        let connection = kk_jdbc_open(runtimeMakeStringRaw("jdbc:sqlite::memory:"), &thrown)
        try #require(thrown == 0)
        defer { kk_jdbc_connection_close(connection) }
        let statement = kk_jdbc_connection_create_statement(connection, &thrown)
        try #require(thrown == 0)
        _ = kk_jdbc_statement_execute_update(
            statement, runtimeMakeStringRaw("CREATE TABLE samples (id INTEGER PRIMARY KEY, value REAL)"), &thrown
        )
        try #require(thrown == 0)
        let insert = kk_jdbc_connection_prepare_statement(
            connection, runtimeMakeStringRaw("INSERT INTO samples VALUES (?, ?)"), &thrown
        )
        try #require(thrown == 0)
        kk_jdbc_prepared_statement_set_int(insert, 1, 7, &thrown)
        try #require(thrown == 0)
        kk_jdbc_prepared_statement_set_double(insert, 2, kk_double_to_bits(3.25), &thrown)
        try #require(thrown == 0)
        #expect(kk_jdbc_prepared_statement_execute_update(insert, &thrown) == 1)
        try #require(thrown == 0)
        #expect(kk_jdbc_prepared_statement_execute_update(insert, &thrown) == 0)
        try checkSQLException(&thrown)
        let select = kk_jdbc_connection_prepare_statement(
            connection, runtimeMakeStringRaw("SELECT id, value FROM samples"), &thrown
        )
        try #require(thrown == 0)
        let rows = kk_jdbc_prepared_statement_execute_query(select, &thrown)
        try #require(thrown == 0)
        #expect(kk_jdbc_result_set_get_int(rows, 1, &thrown) == 0)
        try checkSQLException(&thrown, message: "JDBC result set column index or cursor is invalid")
        try #require(kk_jdbc_result_set_next(rows, &thrown) == 1)
        #expect(kk_jdbc_result_set_get_int(rows, 1, &thrown) == 7)
        #expect(kk_bits_to_double(kk_jdbc_result_set_get_double(rows, 2, &thrown)) == 3.25)
        #expect(kk_jdbc_result_set_next(rows, &thrown) == 0)
        try #require(thrown == 0)
        let reopened = kk_jdbc_prepared_statement_execute_query(select, &thrown)
        try #require(thrown == 0)
        #expect(kk_jdbc_result_set_is_closed(rows) == 1)
        #expect(kk_jdbc_result_set_next(reopened, &thrown) == 1)
        kk_jdbc_connection_close(connection)
        #expect(kk_jdbc_result_set_is_closed(reopened) == 1)
        #expect(kk_jdbc_statement_is_closed(select) == 1)
        #expect(kk_jdbc_connection_is_closed(connection) == 1)
    }

    @Test func closedHandleFailureTakesPrecedenceOverOperationErrors() throws {
        var thrown = 0
        let connection = kk_jdbc_open(runtimeMakeStringRaw("jdbc:sqlite::memory:"), &thrown)
        try #require(thrown == 0)
        defer { kk_jdbc_connection_close(connection) }
        let statement = kk_jdbc_connection_create_statement(connection, &thrown)
        try #require(thrown == 0)
        let sql = runtimeMakeStringRaw("SELECT 'first' UNION ALL SELECT 'second'")
        let rows = kk_jdbc_statement_execute_query(statement, sql, &thrown)
        try #require(thrown == 0)
        try #require(kk_jdbc_result_set_next(rows, &thrown) == 1)
        #expect(runtimeStringFromRaw(kk_jdbc_result_set_get_string(rows, 1, &thrown)) == "first")
        _ = kk_jdbc_statement_execute_update(statement, sql, &thrown)
        try #require(thrown == 0)
        #expect(kk_jdbc_result_set_is_closed(rows) == 1)
        #expect(kk_jdbc_statement_execute_query(statement, runtimeMakeStringRaw("invalid SQL"), &thrown) == 0)
        try checkSQLException(&thrown)
        #expect(kk_jdbc_prepared_statement_execute_query(statement, &thrown) == 0)
        try checkSQLException(&thrown, message: "Prepared statement is invalid")
        kk_jdbc_statement_close(statement)
        let closed = "JDBC statement is closed or invalid"
        #expect(kk_jdbc_statement_execute_update(statement, runtimeNullSentinelInt, &thrown) == 0)
        try checkSQLException(&thrown, message: closed)
        kk_jdbc_prepared_statement_set_int(statement, 0, 0, &thrown)
        try checkSQLException(&thrown, message: closed)
        #expect(kk_jdbc_prepared_statement_execute_query(statement, nil) == 0)
    }
}
