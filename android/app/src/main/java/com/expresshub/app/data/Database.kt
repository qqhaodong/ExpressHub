package com.expresshub.app.data

import android.content.Context
import androidx.room.*
import java.util.concurrent.Callable
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext

@Entity(tableName = "hub_rows", primaryKeys = ["scope", "kind", "id"], indices = [Index("scope", "revision")])
data class Row(val scope: String, val kind: String, val id: String, val body: String, val revision: String = "")

@Dao
interface HubDao {
    @Query("SELECT * FROM hub_rows WHERE scope = :scope")
    fun rows(scope: String): List<Row>
    @Query("SELECT * FROM hub_rows WHERE scope = :scope")
    fun watch(scope: String): Flow<List<Row>>
    @Query("SELECT * FROM hub_rows WHERE scope = :scope AND revision <> '' ORDER BY rowid")
    fun changes(scope: String): List<Row>
    @Query("SELECT * FROM hub_rows WHERE scope = :scope AND kind = :kind AND id = :id")
    fun row(scope: String, kind: String, id: String): Row?
    @Insert(onConflict = OnConflictStrategy.REPLACE)
    fun upsert(values: List<Row>)
    @Query("DELETE FROM hub_rows WHERE scope = :scope AND kind = :kind AND id = :id")
    fun remove(scope: String, kind: String, id: String)
}

@Database(entities = [Row::class], version = 1, exportSchema = true)
abstract class HubDatabase : RoomDatabase() {
    abstract fun dao(): HubDao
    companion object {
        fun open(context: Context) = Room.databaseBuilder(context.applicationContext, HubDatabase::class.java, "express-hub.db").build()
    }
    fun watch(scope: String) = dao().watch(scope).map { Ledger(scope, it).state() }.flowOn(Dispatchers.Default)
    suspend fun snapshot(scope: String) = withContext(Dispatchers.IO) { Ledger(scope, dao().rows(scope)).state() }
    suspend fun <R> edit(scope: String, block: Ledger.() -> R): R = withContext(Dispatchers.IO) {
        runInTransaction(Callable {
            val batch = Ledger(scope, dao().rows(scope))
            val result = batch.block()
            batch.removals.forEach { (kind, id) -> dao().remove(scope, kind, id) }
            if (batch.updates.isNotEmpty()) dao().upsert(batch.updates.values.toList())
            result
        })
    }
}
