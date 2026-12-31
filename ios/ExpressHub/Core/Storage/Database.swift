import Foundation
import SQLite3

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
private final class SQLiteFile {
    let ptr: OpaquePointer
    init(_ url: URL?) throws {
        var connection: OpaquePointer?
        let result = sqlite3_open_v2(url?.path ?? ":memory:", &connection,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard result == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw Problem("无法打开本机数据库")
        }
        ptr = connection
    }
    deinit { sqlite3_close_v2(ptr) }
    func execute(_ sql: String) throws {
        try requireValid(sqlite3_exec(ptr,sql,nil,nil,nil) == SQLITE_OK,"本地数据库操作失败")
    }
    func statement<R>(_ sql: String, _ block: (OpaquePointer) throws -> R) throws -> R {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(ptr,sql,-1,&statement,nil) == SQLITE_OK, let statement else { throw Problem("本地数据访问失败") }
        defer { sqlite3_finalize(statement) }
        return try block(statement)
    }
    func bind(_ stmt: OpaquePointer, _ index: Int32, _ text: String) throws {
        try requireValid(sqlite3_bind_text(stmt,index,text,-1,transient) == SQLITE_OK,"写入本机记录失败")
    }
    func read(_ scope: String) throws -> Hub {
        try statement("SELECT kind,id,body,revision FROM hub_rows WHERE scope=?") { stmt in
            try bind(stmt,1,scope)
            var ledger = Ledger()
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { return ledger.hub }
                guard rc == SQLITE_ROW, let table = Table(rawValue:String(cString:sqlite3_column_text(stmt,0))) else {
                    throw Problem("本机记录格式不受支持")
                }
                let id = String(cString:sqlite3_column_text(stmt,1))
                let len = Int(sqlite3_column_bytes(stmt,2))
                let data = sqlite3_column_blob(stmt,2).map { Data(bytes:$0,count:len) } ?? Data()
                let revision = String(cString:sqlite3_column_text(stmt,3))
                try ledger.load(StorageRow(key:RowKey(table:table,id:id),body:data,revision:revision))
            }
        }
    }
    func commit(_ scope: String, _ ledger: Ledger) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try statement("DELETE FROM hub_rows WHERE scope=? AND kind=? AND id=?") { stmt in
                for key in ledger.removals {
                    sqlite3_reset(stmt)
                    try bind(stmt,1,scope)
                    try bind(stmt,2,key.table.rawValue)
                    try bind(stmt,3,key.id)
                    try requireValid(sqlite3_step(stmt) == SQLITE_DONE,"删除本机记录失败")
                }
            }
            try statement("INSERT OR REPLACE INTO hub_rows(scope,kind,id,body,revision) VALUES(?,?,?,?,?)") { stmt in
                for (key,row) in ledger.updates {
                    sqlite3_reset(stmt)
                    try bind(stmt,1,scope)
                    try bind(stmt,2,key.table.rawValue)
                    try bind(stmt,3,key.id)
                    let rc = row.body.isEmpty ? sqlite3_bind_zeroblob(stmt,4,0) : row.body.withUnsafeBytes {
                        sqlite3_bind_blob(stmt,4,$0.baseAddress,Int32($0.count),transient)
                    }
                    try requireValid(rc == SQLITE_OK, "写入包裹信息失败")
                    try bind(stmt,5,row.revision)
                    try requireValid(sqlite3_step(stmt) == SQLITE_DONE,"保存本机记录失败，请检查存储空间")
                }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}

/// A single actor owns the WAL connection. A failed mutation never replaces the current snapshot.
actor Database {
    private let file: SQLiteFile
    private var currentScope = ""
    private var hub = Hub()
    private var generation: UInt64 = 0

    init(memory: Bool = false, override: URL? = nil) throws {
        let path: URL?
        if memory { path = nil }
        else if let override { path = override }
        else {
            var parent = URL.applicationSupportDirectory.appending(path:"ExpressHub",directoryHint:.isDirectory)
            try FileManager.default.createDirectory(at:parent,withIntermediateDirectories:true,attributes:[
                .protectionKey:FileProtectionType.completeUntilFirstUserAuthentication])
            var props = URLResourceValues()
            props.isExcludedFromBackup = true
            try parent.setResourceValues(props)
            path = parent.appending(path:"records.sqlite")
        }
        let db = try SQLiteFile(path)
        try db.execute("""
        PRAGMA journal_mode=WAL;
        PRAGMA busy_timeout=4000;
        CREATE TABLE IF NOT EXISTS hub_rows (
          scope TEXT NOT NULL, kind TEXT NOT NULL, id TEXT NOT NULL, body BLOB NOT NULL,
          revision TEXT NOT NULL, PRIMARY KEY(scope,kind,id)
        ) WITHOUT ROWID;
        PRAGMA user_version=1;
        """)
        file = db
    }
    func snapshot(_ scope: String) throws -> Hub {
        if scope != currentScope {
            hub = try file.read(scope)
            currentScope = scope
            generation &+= 1
            hub.generation = generation
        }
        return hub
    }
    func change<V: Sendable>(_ scope: String, _ block: @Sendable (inout Ledger) throws -> V) throws -> (Hub,V) {
        var ledger = Ledger(hub:try snapshot(scope))
        let result = try block(&ledger)
        if !ledger.updates.isEmpty || !ledger.removals.isEmpty {
            try file.commit(scope,ledger)
            generation &+= 1
            ledger.hub.generation = generation
            hub = ledger.hub
        }
        return (hub,result)
    }
}
