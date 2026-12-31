import CSQLite
import Foundation

private final class RuntimeJDBCConnectionBox {
    var database: OpaquePointer?
    var isClosed: Bool { database == nil }
    var statements: [RuntimeJDBCStatementBox] = []

    init(database: OpaquePointer) {
        self.database = database
    }
}

private final class RuntimeJDBCStatementBox {
    weak var connection: RuntimeJDBCConnectionBox?
    let isPrepared: Bool
    var sqliteStatement: OpaquePointer?
    var isClosed = false
    weak var resultSet: RuntimeJDBCResultSetBox?

    init(connection: RuntimeJDBCConnectionBox, isPrepared: Bool, sqliteStatement: OpaquePointer? = nil) {
        self.connection = connection
        self.isPrepared = isPrepared
        self.sqliteStatement = sqliteStatement
    }
}

private final class RuntimeJDBCResultSetBox {
    let statement: RuntimeJDBCStatementBox
    let sqliteStatement: OpaquePointer
    let ownsStatement: Bool
    var isClosed = false
    var hasCurrentRow = false

    init(statement: RuntimeJDBCStatementBox, sqliteStatement: OpaquePointer, ownsStatement: Bool) {
        self.statement = statement
        self.sqliteStatement = sqliteStatement
        self.ownsStatement = ownsStatement
    }
}

private final class RuntimeSQLExceptionBox: RuntimeThrowableBox {
    override var exceptionFQName: String {
        "java.sql.SQLException"
    }

    override var exceptionHierarchyFQNames: [String] {
        ["java.sql.SQLException", "kotlin.Exception", "kotlin.Throwable"]
    }

    override var renderedMessage: String {
        runtimeRenderedExceptionMessage("SQLException", message)
    }
}

private func runtimeAllocateSQLException(message: String?, messageRaw: Int = 0) -> Int {
    registerRuntimeObject(RuntimeSQLExceptionBox(message: message, messageRaw: messageRaw))
}

private func runtimeJDBCFailure(_ message: String) -> RuntimeThrownHandle {
    RuntimeThrownHandle(runtimeAllocateSQLException(message: message))
}

private func runtimeJDBCErrorMessage(_ database: OpaquePointer?, fallback: String) -> String {
    guard let database, let message = sqlite3_errmsg(database) else {
        return fallback
    }
    return String(cString: message)
}

private func runtimeJDBCCloseResultSet(_ resultSet: RuntimeJDBCResultSetBox) {
    guard !resultSet.isClosed else { return }
    resultSet.isClosed = true
    if resultSet.ownsStatement {
        _ = sqlite3_finalize(resultSet.sqliteStatement)
    } else {
        _ = sqlite3_reset(resultSet.sqliteStatement)
    }
    if resultSet.statement.resultSet === resultSet {
        resultSet.statement.resultSet = nil
    }
}

private func runtimeJDBCCloseStatement(_ statement: RuntimeJDBCStatementBox) {
    guard !statement.isClosed else { return }
    if let resultSet = statement.resultSet {
        runtimeJDBCCloseResultSet(resultSet)
    }
    if statement.isPrepared, let sqliteStatement = statement.sqliteStatement {
        _ = sqlite3_finalize(sqliteStatement)
        statement.sqliteStatement = nil
    }
    statement.isClosed = true
}

private func runtimeJDBCOpenStatement(_ raw: Int) throws -> RuntimeJDBCStatementBox {
    guard let statement = resolveRuntimeHandle(raw, as: RuntimeJDBCStatementBox.self),
          !statement.isClosed, statement.connection?.isClosed == false else {
        throw runtimeJDBCFailure("JDBC statement is closed or invalid")
    }
    return statement
}

private func runtimeJDBCPrepare(database: OpaquePointer, sql: String, fallback: String) throws -> OpaquePointer {
    var sqliteStatement: OpaquePointer?
    let result = sql.withCString { sqlite3_prepare_v2(database, $0, -1, &sqliteStatement, nil) }
    guard result == SQLITE_OK, let sqliteStatement else {
        throw runtimeJDBCFailure(runtimeJDBCErrorMessage(database, fallback: fallback))
    }
    return sqliteStatement
}

private func runtimeJDBCPrepareRegularStatement(
    _ raw: Int, sqlRaw: Int, fallback: String
) throws -> (statement: RuntimeJDBCStatementBox, database: OpaquePointer, sqliteStatement: OpaquePointer) {
    let statement = try runtimeJDBCOpenStatement(raw)
    guard !statement.isPrepared, let database = statement.connection?.database else {
        throw runtimeJDBCFailure("Statement is not a regular JDBC statement")
    }
    guard let sql = runtimeStringFromRaw(sqlRaw) else { throw runtimeJDBCFailure("SQL is invalid") }
    if let previous = statement.resultSet { runtimeJDBCCloseResultSet(previous) }
    let sqliteStatement = try runtimeJDBCPrepare(database: database, sql: sql, fallback: fallback)
    return (statement, database, sqliteStatement)
}

private func runtimeJDBCStepToCompletion(_ sqliteStatement: OpaquePointer) -> Int32 {
    var result: Int32
    repeat {
        result = sqlite3_step(sqliteStatement)
    } while result == SQLITE_ROW
    return result
}

@_cdecl("__kk_jdbc_open")
public func kk_jdbc_open(_ urlRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let url = runtimeStringFromRaw(urlRaw), url.hasPrefix("jdbc:sqlite:") else {
            throw runtimeJDBCFailure("Only jdbc:sqlite: URLs are supported")
        }

        let path = String(url.dropFirst("jdbc:sqlite:".count))
        var database: OpaquePointer?
        let result = path.withCString { sqlite3_open($0, &database) }
        guard result == SQLITE_OK, let database else {
            let message = runtimeJDBCErrorMessage(database, fallback: "Unable to open SQLite database")
            if let database { _ = sqlite3_close_v2(database) }
            throw runtimeJDBCFailure(message)
        }
        return registerRuntimeObject(RuntimeJDBCConnectionBox(database: database))
    }
}

@_cdecl("__kk_jdbc_connection_is_closed")
public func kk_jdbc_connection_is_closed(_ connectionRaw: Int) -> Int {
    guard let connection = resolveRuntimeHandle(connectionRaw, as: RuntimeJDBCConnectionBox.self) else { return 1 }
    return connection.isClosed ? 1 : 0
}

@_cdecl("__kk_jdbc_connection_create_statement")
public func kk_jdbc_connection_create_statement(
    _ connectionRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let connection = resolveRuntimeHandle(connectionRaw, as: RuntimeJDBCConnectionBox.self),
              !connection.isClosed
        else {
            throw runtimeJDBCFailure("JDBC connection is closed or invalid")
        }
        let statement = RuntimeJDBCStatementBox(connection: connection, isPrepared: false)
        connection.statements.append(statement)
        return registerRuntimeObject(statement)
    }
}

@_cdecl("__kk_jdbc_connection_prepare_statement")
public func kk_jdbc_connection_prepare_statement(
    _ connectionRaw: Int,
    _ sqlRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let connection = resolveRuntimeHandle(connectionRaw, as: RuntimeJDBCConnectionBox.self),
              let database = connection.database
        else {
            throw runtimeJDBCFailure("JDBC connection is closed or invalid")
        }
        guard let sql = runtimeStringFromRaw(sqlRaw) else {
            throw runtimeJDBCFailure("Prepared statement SQL is invalid")
        }
        let sqliteStatement = try runtimeJDBCPrepare(database: database, sql: sql, fallback: "Unable to prepare SQL")
        let statement = RuntimeJDBCStatementBox(
            connection: connection,
            isPrepared: true,
            sqliteStatement: sqliteStatement
        )
        connection.statements.append(statement)
        return registerRuntimeObject(statement)
    }
}

@_cdecl("__kk_jdbc_connection_close")
public func kk_jdbc_connection_close(_ connectionRaw: Int) {
    guard let connection = resolveRuntimeHandle(connectionRaw, as: RuntimeJDBCConnectionBox.self),
          let database = connection.database else { return }
    for statement in connection.statements {
        runtimeJDBCCloseStatement(statement)
    }
    connection.statements.removeAll()
    _ = sqlite3_close_v2(database)
    connection.database = nil
}

@_cdecl("__kk_jdbc_statement_is_closed")
public func kk_jdbc_statement_is_closed(_ statementRaw: Int) -> Int {
    guard let statement = resolveRuntimeHandle(statementRaw, as: RuntimeJDBCStatementBox.self) else { return 1 }
    return statement.isClosed || statement.connection?.isClosed != false ? 1 : 0
}

@_cdecl("__kk_jdbc_statement_execute_update")
public func kk_jdbc_statement_execute_update(
    _ statementRaw: Int,
    _ sqlRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        let (_, database, sqliteStatement) = try runtimeJDBCPrepareRegularStatement(
            statementRaw, sqlRaw: sqlRaw, fallback: "Unable to prepare SQL"
        )
        let result = runtimeJDBCStepToCompletion(sqliteStatement)
        _ = sqlite3_finalize(sqliteStatement)
        guard result == SQLITE_DONE else {
            throw runtimeJDBCFailure(runtimeJDBCErrorMessage(database, fallback: "Unable to execute SQL"))
        }
        return Int(sqlite3_changes(database))
    }
}

@_cdecl("__kk_jdbc_statement_execute_query")
public func kk_jdbc_statement_execute_query(
    _ statementRaw: Int,
    _ sqlRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        let (statement, _, sqliteStatement) = try runtimeJDBCPrepareRegularStatement(
            statementRaw, sqlRaw: sqlRaw, fallback: "Unable to prepare query"
        )
        let resultSet = RuntimeJDBCResultSetBox(
            statement: statement,
            sqliteStatement: sqliteStatement,
            ownsStatement: true
        )
        statement.resultSet = resultSet
        return registerRuntimeObject(resultSet)
    }
}

@_cdecl("__kk_jdbc_statement_close")
public func kk_jdbc_statement_close(_ statementRaw: Int) {
    guard let statement = resolveRuntimeHandle(statementRaw, as: RuntimeJDBCStatementBox.self) else { return }
    runtimeJDBCCloseStatement(statement)
}

@_cdecl("__kk_jdbc_prepared_statement_set_double")
public func kk_jdbc_prepared_statement_set_double(
    _ statementRaw: Int,
    _ parameterIndex: Int,
    _ valueBits: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) {
    runtimeThrowingBridge(outThrown) {
        let statement = try runtimeJDBCOpenStatement(statementRaw)
        guard statement.isPrepared, let sqliteStatement = statement.sqliteStatement,
              let index = Int32(exactly: parameterIndex), parameterIndex >= 1
        else {
            throw runtimeJDBCFailure("Prepared statement parameter index is invalid")
        }
        if let resultSet = statement.resultSet { runtimeJDBCCloseResultSet(resultSet) }
        let value = Double(bitPattern: UInt64(bitPattern: Int64(valueBits)))
        let result = sqlite3_bind_double(sqliteStatement, index, value)
        if result != SQLITE_OK {
            throw runtimeJDBCFailure(runtimeJDBCErrorMessage(statement.connection?.database, fallback: "Unable to bind Double"))
        }
    }
}

@_cdecl("__kk_jdbc_prepared_statement_set_int")
public func kk_jdbc_prepared_statement_set_int(
    _ statementRaw: Int,
    _ parameterIndex: Int,
    _ value: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) {
    runtimeThrowingBridge(outThrown) {
        let statement = try runtimeJDBCOpenStatement(statementRaw)
        guard statement.isPrepared, let sqliteStatement = statement.sqliteStatement,
              let index = Int32(exactly: parameterIndex), parameterIndex >= 1,
              let sqliteValue = Int32(exactly: value)
        else {
            throw runtimeJDBCFailure("Prepared statement parameter index or Int value is invalid")
        }
        if let resultSet = statement.resultSet { runtimeJDBCCloseResultSet(resultSet) }
        let result = sqlite3_bind_int(sqliteStatement, index, sqliteValue)
        if result != SQLITE_OK {
            throw runtimeJDBCFailure(runtimeJDBCErrorMessage(statement.connection?.database, fallback: "Unable to bind Int"))
        }
    }
}

@_cdecl("__kk_jdbc_prepared_statement_execute_update")
public func kk_jdbc_prepared_statement_execute_update(
    _ statementRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        let statement = try runtimeJDBCOpenStatement(statementRaw)
        guard statement.isPrepared, let database = statement.connection?.database,
              let sqliteStatement = statement.sqliteStatement
        else {
            throw runtimeJDBCFailure("Prepared statement is invalid")
        }
        if let resultSet = statement.resultSet { runtimeJDBCCloseResultSet(resultSet) }
        _ = sqlite3_reset(sqliteStatement)
        let result = runtimeJDBCStepToCompletion(sqliteStatement)
        guard result == SQLITE_DONE else {
            throw runtimeJDBCFailure(runtimeJDBCErrorMessage(database, fallback: "Unable to execute prepared SQL"))
        }
        return Int(sqlite3_changes(database))
    }
}

@_cdecl("__kk_jdbc_prepared_statement_execute_query")
public func kk_jdbc_prepared_statement_execute_query(
    _ statementRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        let statement = try runtimeJDBCOpenStatement(statementRaw)
        guard statement.isPrepared, let sqliteStatement = statement.sqliteStatement
        else {
            throw runtimeJDBCFailure("Prepared statement is invalid")
        }
        if let previousResult = statement.resultSet { runtimeJDBCCloseResultSet(previousResult) }
        _ = sqlite3_reset(sqliteStatement)
        let resultSet = RuntimeJDBCResultSetBox(
            statement: statement,
            sqliteStatement: sqliteStatement,
            ownsStatement: false
        )
        statement.resultSet = resultSet
        return registerRuntimeObject(resultSet)
    }
}

@_cdecl("__kk_jdbc_result_set_is_closed")
public func kk_jdbc_result_set_is_closed(_ resultSetRaw: Int) -> Int {
    guard let resultSet = resolveRuntimeHandle(resultSetRaw, as: RuntimeJDBCResultSetBox.self) else { return 1 }
    return resultSet.isClosed || resultSet.statement.isClosed || resultSet.statement.connection?.isClosed != false ? 1 : 0
}

@_cdecl("__kk_jdbc_result_set_next")
public func kk_jdbc_result_set_next(
    _ resultSetRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let resultSet = resolveRuntimeHandle(resultSetRaw, as: RuntimeJDBCResultSetBox.self), !resultSet.isClosed,
              !resultSet.statement.isClosed, let database = resultSet.statement.connection?.database
        else {
            throw runtimeJDBCFailure("JDBC result set is closed or invalid")
        }
        let result = sqlite3_step(resultSet.sqliteStatement)
        if result == SQLITE_ROW {
            resultSet.hasCurrentRow = true
            return 1
        }
        resultSet.hasCurrentRow = false
        if result == SQLITE_DONE { return 0 }
        throw runtimeJDBCFailure(runtimeJDBCErrorMessage(database, fallback: "Unable to advance result set"))
    }
}

private func runtimeJDBCColumn(
    _ raw: Int,
    columnIndex: Int
) throws -> (resultSet: RuntimeJDBCResultSetBox, index: Int32) {
    guard let resultSet = resolveRuntimeHandle(raw, as: RuntimeJDBCResultSetBox.self), !resultSet.isClosed,
          !resultSet.statement.isClosed, resultSet.hasCurrentRow,
          let index = Int32(exactly: columnIndex), columnIndex >= 1
    else {
        throw runtimeJDBCFailure("JDBC result set column index or cursor is invalid")
    }
    return (resultSet, index - 1)
}

@_cdecl("__kk_jdbc_result_set_get_int")
public func kk_jdbc_result_set_get_int(
    _ resultSetRaw: Int,
    _ columnIndex: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        let column = try runtimeJDBCColumn(resultSetRaw, columnIndex: columnIndex)
        return Int(sqlite3_column_int(column.resultSet.sqliteStatement, column.index))
    }
}

@_cdecl("__kk_jdbc_result_set_get_string")
public func kk_jdbc_result_set_get_string(
    _ resultSetRaw: Int,
    _ columnIndex: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        let column = try runtimeJDBCColumn(resultSetRaw, columnIndex: columnIndex)
        guard let text = sqlite3_column_text(column.resultSet.sqliteStatement, column.index) else {
            return runtimeMakeStringRaw("")
        }
        let cString = UnsafeRawPointer(text).assumingMemoryBound(to: CChar.self)
        return runtimeMakeStringRaw(String(cString: cString))
    }
}

@_cdecl("__kk_jdbc_result_set_get_double")
public func kk_jdbc_result_set_get_double(
    _ resultSetRaw: Int,
    _ columnIndex: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        let column = try runtimeJDBCColumn(resultSetRaw, columnIndex: columnIndex)
        let value = sqlite3_column_double(column.resultSet.sqliteStatement, column.index)
        return Int(bitPattern: UInt(value.bitPattern))
    }
}

@_cdecl("__kk_jdbc_result_set_close")
public func kk_jdbc_result_set_close(_ resultSetRaw: Int) {
    guard let resultSet = resolveRuntimeHandle(resultSetRaw, as: RuntimeJDBCResultSetBox.self) else { return }
    runtimeJDBCCloseResultSet(resultSet)
}

@_cdecl("__kk_jdbc_sql_exception_new")
public func kk_jdbc_sql_exception_new() -> Int {
    runtimeAllocateSQLException(message: nil)
}

@_cdecl("__kk_jdbc_sql_exception_new_message")
public func kk_jdbc_sql_exception_new_message(_ messageRaw: Int) -> Int {
    runtimeAllocateSQLException(
        message: runtimeStringFromRaw(messageRaw),
        messageRaw: messageRaw == runtimeNullSentinelInt ? 0 : messageRaw
    )
}
