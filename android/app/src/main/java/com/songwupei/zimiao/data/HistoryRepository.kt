package com.songwupei.zimiao.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.floor

/**
 * 查字记录：本机 JSON 落盘 + CSV/TXT 报表 + STD-001 JSON 备份（含导入）。
 *
 * 与鸿蒙版 LookupHistory / HistoryStore 同一份数据合同：同字一条、再看 +1、
 * 上限 500；备份信封 magic/envelope/app/payloadKind/payloadVersion 逐字一致，
 * 鸿蒙版的备份可以直接导进 Android 版，反之亦然。
 */
class HistoryRepository(
    private val context: Context,
    private val settings: SettingsRepository,
) {
    companion object {
        const val CAP = 500
        const val MAGIC = "songwupei-backup"
        const val ENVELOPE = 1
        const val APP_ID = "zimiao"
        const val APP_NAME = "字苗"
        const val PAYLOAD_KIND = "zimiao.history"
        const val PAYLOAD_VERSION = 1
    }

    private val mutex = Mutex()
    private val file = File(context.filesDir, "lookup-history.json")

    @Volatile
    private var records: List<LookupRecord> = emptyList()

    @Volatile
    private var keep: BackupKeep = BackupKeep()

    @Volatile
    var loaded: Boolean = false
        private set

    suspend fun ensureLoaded() {
        if (loaded) return
        mutex.withLock {
            if (loaded) return
            withContext(Dispatchers.IO) { readFile() }
        }
    }

    private fun readFile() {
        if (!file.exists() || file.length() == 0L) {
            loaded = true
            return
        }
        try {
            val parsed = parseHistoryFile(file.readText(Charsets.UTF_8))
            if (parsed.first) {
                records = parsed.second
                keep = parsed.third
            } else {
                // 坏档留证后从空开始，别让一次坏写毁掉整个功能
                val bad = File(context.filesDir, "lookup-history.bad-${System.currentTimeMillis()}.json")
                runCatching { file.copyTo(bad, overwrite = true) }
            }
        } catch (_: Exception) {
            // 读不到按空记录处理
        }
        loaded = true
    }

    fun records(): List<LookupRecord> = records

    /** 详情页成功打开一个字：开关关掉只停止新增，不删已有 */
    suspend fun record(char: String): Boolean {
        ensureLoaded()
        if (!settings.historyEnabled || char.isEmpty()) return false
        mutex.withLock {
            records = recordView(records, char, System.currentTimeMillis(), CAP)
            withContext(Dispatchers.IO) { persist() }
        }
        return true
    }

    suspend fun remove(char: String) {
        ensureLoaded()
        mutex.withLock {
            records = removeRecord(records, char, CAP)
            withContext(Dispatchers.IO) { persist() }
        }
    }

    suspend fun clear() {
        ensureLoaded()
        mutex.withLock {
            records = emptyList()
            keep = BackupKeep()
            withContext(Dispatchers.IO) { persist() }
        }
    }

    fun rows(metaOf: (String) -> HistoryMeta?): List<HistoryRow> {
        val out = ArrayList<HistoryRow>(records.size)
        for ((i, r) in records.withIndex()) {
            val m = metaOf(r.char)
            if (m == null) {
                out.add(HistoryRow(i + 1, r.char, r.at, r.count, "", "", 0, 0, false))
            } else {
                out.add(HistoryRow(i + 1, r.char, r.at, r.count, m.pinyin, m.radical, m.strokes, m.level, true))
            }
        }
        return out
    }

    fun groups(rows: List<HistoryRow>, now: Long): List<HistoryGroup> {
        val out = ArrayList<HistoryGroup>()
        var current: HistoryGroup? = null
        for (row in rows) {
            val day = localDayStart(row.at)
            if (current == null || current.key != "$day") {
                current = HistoryGroup("$day", dayTitle(day, now), ArrayList())
                out.add(current)
            }
            (current.rows as ArrayList).add(row)
        }
        return out
    }

    // ---------- 报表 ----------

    fun csv(rows: List<HistoryRow>): String {
        val sb = StringBuilder()
        sb.append('\uFEFF')
        sb.append("序号,汉字,拼音,部首,笔画,规范级别,查看次数,最近查看\r\n")
        for (row in rows) {
            val cells = listOf(
                "${row.index}",
                csvEscape(row.char),
                csvEscape(row.pinyin),
                csvEscape(row.radical),
                if (row.strokes > 0) "${row.strokes}" else "",
                if (row.known) csvEscape(levelText(row.level)) else "",
                "${row.count}",
                csvEscape(formatDateTime(row.at)),
            )
            sb.append(cells.joinToString(",")).append("\r\n")
        }
        return sb.toString()
    }

    fun txt(rows: List<HistoryRow>, exportedAt: Long): String {
        val sb = StringBuilder()
        sb.append("字苗 · 查字记录\n")
        sb.append("导出时间：").append(formatDateTime(exportedAt)).append('\n')
        sb.append("共 ").append(rows.size).append(" 个字\n\n")
        for (row in rows) {
            if (!row.known) {
                sb.append("${row.index}. ${row.char}  （不在当前字库范围）  ")
                    .append("查看 ${row.count} 次  ${formatDateTime(row.at)}\n")
                continue
            }
            val bits = ArrayList<String>()
            if (row.pinyin.isNotEmpty()) bits.add(row.pinyin)
            if (row.radical.isNotEmpty()) bits.add("${row.radical}部")
            if (row.strokes > 0) bits.add("${row.strokes}画")
            bits.add(levelText(row.level))
            sb.append("${row.index}. ${row.char}  ${bits.joinToString(" · ")}  ")
                .append("查看 ${row.count} 次  ${formatDateTime(row.at)}\n")
        }
        return sb.toString()
    }

    // ---------- STD-001 备份 ----------

    fun buildBackupJson(records: List<LookupRecord>, appVersion: String, device: String,
                        exportedAtIso: String, keep: BackupKeep): String {
        val payload = JSONObject()
        val pk = keep.payload.keys()
        while (pk.hasNext()) {
            val k = pk.next()
            payload.put(k, keep.payload.get(k))
        }
        val list = JSONArray()
        for (r in records) {
            val item = JSONObject()
            keep.records[r.char]?.let { extra ->
                val ek = extra.keys()
                while (ek.hasNext()) {
                    val k = ek.next()
                    item.put(k, extra.get(k))
                }
            }
            item.put("char", r.char)
            item.put("at", r.at)
            item.put("count", r.count)
            list.put(item)
        }
        payload.put("records", list)

        val env = JSONObject()
        env.put("magic", MAGIC)
        env.put("envelope", ENVELOPE)
        env.put("app", APP_ID)
        env.put("appName", APP_NAME)
        env.put("appVersion", appVersion)
        env.put("exportedAt", exportedAtIso)
        env.put("device", device)
        env.put("payloadKind", PAYLOAD_KIND)
        env.put("payloadVersion", PAYLOAD_VERSION)
        env.put("payload", payload)
        return env.toString()
    }

    /** 读一份备份；校验是整份的，任何一条不对就整份拒绝，不半量导入 */
    fun parseBackup(text: String): ParseResult {
        val clean = if (text.isNotEmpty() && text[0] == '\uFEFF') text.substring(1) else text
        val top = try {
            JSONObject(clean)
        } catch (_: Exception) {
            return ParseResult(false, error = "这不是备份文件（内容不是 JSON）")
        }
        if (top.optString("magic", "") != MAGIC) {
            return ParseResult(false, error = "这不是备份文件")
        }
        val app = top.optString("app", "")
        val writtenName = top.optString("appName", "")
        val whoName = if (writtenName.isNotEmpty()) writtenName else app
        if (app != APP_ID) {
            return ParseResult(
                false,
                error = if (app.isNotEmpty()) "这是「$whoName」的备份，请到「$whoName」里恢复"
                else "这份备份没有写是哪个应用的，本机读不了",
            )
        }
        val envelope = top.optDouble("envelope", 0.0)
        if (!(envelope >= 1) || floor(envelope) != envelope) {
            return ParseResult(false, error = "备份文件不完整或已损坏（信封版本号不对）")
        }
        if (envelope > ENVELOPE) {
            return ParseResult(false, error = "备份文件来自更新版本的「$APP_NAME」（信封 v${envelope.toInt()}），本机读不了")
        }
        val kind = top.optString("payloadKind", "")
        if (kind.isEmpty()) {
            return ParseResult(false, error = "备份文件不完整或已损坏（信封缺少内容格式）")
        }
        if (kind != PAYLOAD_KIND) {
            return ParseResult(false, error = "这是「$APP_NAME」的备份，但内容格式（$kind）本机读不了")
        }
        val pv = top.optDouble("payloadVersion", 0.0)
        if (!(pv >= 1) || floor(pv) != pv) {
            return ParseResult(false, error = "备份文件不完整或已损坏（格式版本号不对）")
        }
        if (pv > PAYLOAD_VERSION) {
            return ParseResult(false, error = "备份文件来自更新版本的「$APP_NAME」（格式 v${pv.toInt()}），本机读不了")
        }
        val payload = top.optJSONObject("payload")
            ?: return ParseResult(false, error = "备份文件不完整或已损坏（没有 payload）")
        val arr = payload.optJSONArray("records")
            ?: return ParseResult(false, error = "备份文件不完整或已损坏（没有记录列表）")

        val keep = BackupKeep()
        val pk = payload.keys()
        while (pk.hasNext()) {
            val k = pk.next()
            if (k != "records") keep.payload.put(k, payload.get(k))
        }

        val out = ArrayList<LookupRecord>(arr.length())
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i)
                ?: return ParseResult(false, error = "备份文件不完整或已损坏（第 ${i + 1} 条记录不是对象）")
            val ch = item.optString("char", "")
            if (ch.isEmpty()) {
                return ParseResult(false, error = "备份文件不完整或已损坏（第 ${i + 1} 条记录缺少汉字）")
            }
            if (!isSingleChar(ch)) {
                return ParseResult(false, error = "备份文件不完整或已损坏（第 ${i + 1} 条记录不是一个汉字）")
            }
            val at = item.optDouble("at", 0.0)
            if (!(at > 0) || floor(at) != at) {
                return ParseResult(false, error = "备份文件不完整或已损坏（第 ${i + 1} 条记录的时间不对）")
            }
            val count = item.optDouble("count", 0.0)
            if (!(count >= 1) || floor(count) != count) {
                return ParseResult(false, error = "备份文件不完整或已损坏（第 ${i + 1} 条记录的次数不对）")
            }
            val extra = JSONObject()
            var extraCount = 0
            val keys = item.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                if (k != "char" && k != "at" && k != "count") {
                    extra.put(k, item.get(k))
                    extraCount++
                }
            }
            if (extraCount > 0) keep.records[ch] = extra
            out.add(LookupRecord(ch, at.toLong(), count.toInt()))
        }
        return ParseResult(true, records = out, keep = keep)
    }

    /** 导入合并：同字取最近时间、较大次数；同一份重导幂等 */
    suspend fun mergeImport(parsed: ParseResult): ParseResult {
        ensureLoaded()
        if (!parsed.ok) return parsed
        mutex.withLock {
            val result = mergeImported(records, parsed.records, CAP)
            keep = mergeKeep(keep, parsed.keep)
            records = result.records
            withContext(Dispatchers.IO) { persist() }
            return ParseResult(
                true, result.records, keep, "",
                added = result.added, updated = result.updated, dropped = result.dropped,
            )
        }
    }

    fun currentKeep(): BackupKeep = keep

    // ---------- 文件 ----------

    private fun persist() {
        try {
            val top = JSONObject()
            top.put("v", 1)
            val arr = JSONArray()
            for (r in records) {
                val item = JSONObject()
                item.put("char", r.char)
                item.put("at", r.at)
                item.put("count", r.count)
                arr.put(item)
            }
            top.put("records", arr)
            val kept = JSONObject()
            kept.put("payload", keep.payload)
            val keptRecords = JSONObject()
            for (r in records) {
                keep.records[r.char]?.let { keptRecords.put(r.char, it) }
            }
            kept.put("records", keptRecords)
            top.put("keep", kept)

            val tmp = File(file.parentFile, file.name + ".tmp")
            tmp.writeText(top.toString(), Charsets.UTF_8)
            if (!tmp.renameTo(file)) {
                file.writeText(top.toString(), Charsets.UTF_8)
                tmp.delete()
            }
        } catch (_: Exception) {
            // 写盘失败不炸 UI：内存里的记录还在，下次再试
        }
    }

    private fun parseHistoryFile(text: String): Triple<Boolean, List<LookupRecord>, BackupKeep> {
        if (text.isEmpty()) return Triple(true, emptyList(), BackupKeep())
        val top = try {
            JSONObject(text)
        } catch (_: Exception) {
            return Triple(false, emptyList(), BackupKeep())
        }
        val v = top.optDouble("v", 0.0)
        if (v > 1) return Triple(false, emptyList(), BackupKeep())
        val records = recordsFromJson(top.optJSONArray("records"))
        val keep = keepFromJson(top.optJSONObject("keep"))
        return Triple(true, records, keep)
    }

    private fun recordsFromJson(arr: JSONArray?): List<LookupRecord> {
        if (arr == null) return emptyList()
        val out = ArrayList<LookupRecord>()
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i) ?: continue
            val ch = item.optString("char", "")
            val at = item.optDouble("at", 0.0)
            val count = item.optDouble("count", 0.0)
            if (isSingleChar(ch) && at > 0 && floor(at) == at &&
                count >= 1 && floor(count) == count
            ) {
                out.add(LookupRecord(ch, at.toLong(), count.toInt()))
            }
        }
        return normalizeRecords(out, CAP)
    }

    private fun keepFromJson(raw: JSONObject?): BackupKeep {
        val keep = BackupKeep()
        raw ?: return keep
        raw.optJSONObject("payload")?.let { p ->
            val keys = p.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                keep.payload.put(k, p.get(k))
            }
        }
        raw.optJSONObject("records")?.let { rec ->
            val keys = rec.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                rec.optJSONObject(k)?.let { keep.records[k] = it }
            }
        }
        return keep
    }

    // ---------- 纯逻辑 ----------

    private fun normalizeRecords(input: List<LookupRecord>, cap: Int): List<LookupRecord> {
        val map = LinkedHashMap<String, LookupRecord>()
        for (r in input) {
            if (r.char.isEmpty()) continue
            val prev = map[r.char]
            map[r.char] = if (prev == null) r else LookupRecord(
                r.char, maxOf(r.at, prev.at), maxOf(r.count, prev.count),
            )
        }
        val out = map.values.sortedWith(compareByDescending<LookupRecord> { it.at }
            .thenBy { it.char.codePointAt(0) })
        return if (out.size > cap) out.subList(0, cap) else out
    }

    private fun recordView(records: List<LookupRecord>, char: String, now: Long, cap: Int): List<LookupRecord> {
        val out = ArrayList<LookupRecord>(records.size + 1)
        var found = false
        for (r in records) {
            if (r.char == char) {
                out.add(LookupRecord(char, now, r.count + 1))
                found = true
            } else {
                out.add(r)
            }
        }
        if (!found) out.add(LookupRecord(char, now, 1))
        return normalizeRecords(out, cap)
    }

    private fun removeRecord(records: List<LookupRecord>, char: String, cap: Int): List<LookupRecord> =
        normalizeRecords(records.filter { it.char != char }, cap)

    private fun mergeImported(local: List<LookupRecord>, imported: List<LookupRecord>, cap: Int): MergeResult {
        val before = local.associateBy { it.char }
        val incoming = LinkedHashMap<String, LookupRecord>()
        for (r in imported) {
            if (r.char.isEmpty()) continue
            val prev = incoming[r.char]
            incoming[r.char] = if (prev == null) r else LookupRecord(
                r.char, maxOf(r.at, prev.at), maxOf(r.count, prev.count),
            )
        }
        val merged = ArrayList(local)
        val pos = HashMap<String, Int>()
        for (i in merged.indices) pos[merged[i].char] = i
        for (r in incoming.values) {
            val at = pos[r.char] ?: -1
            if (at < 0) {
                pos[r.char] = merged.size
                merged.add(r)
            } else {
                val prev = merged[at]
                val nextAt = maxOf(r.at, prev.at)
                val nextCount = maxOf(r.count, prev.count)
                if (nextAt != prev.at || nextCount != prev.count) {
                    merged[at] = LookupRecord(r.char, nextAt, nextCount)
                }
            }
        }
        val out = normalizeRecords(merged, cap)
        val kept = out.map { it.char }.toHashSet()

        var added = 0
        var updated = 0
        for (r in incoming.values) {
            if (!kept.contains(r.char)) continue
            val b = before[r.char]
            if (b == null) added++
            else if (r.at > b.at || r.count > b.count) updated++
        }
        val union = before.keys + incoming.keys
        val dropped = if (union.size > out.size) union.size - out.size else 0
        return MergeResult(out, added, updated, dropped)
    }

    private fun mergeKeep(current: BackupKeep, incoming: BackupKeep): BackupKeep {
        val out = BackupKeep()
        val ck = current.payload.keys()
        while (ck.hasNext()) {
            val k = ck.next()
            out.payload.put(k, current.payload.get(k))
        }
        val ik = incoming.payload.keys()
        while (ik.hasNext()) {
            val k = ik.next()
            if (!out.payload.has(k)) out.payload.put(k, incoming.payload.get(k))
        }
        for ((key, value) in current.records) out.records[key] = value
        for ((key, value) in incoming.records) {
            val prev = out.records[key]
            if (prev == null) {
                out.records[key] = value
                continue
            }
            val merged = JSONObject(prev.toString())
            val nk = value.keys()
            while (nk.hasNext()) {
                val k = nk.next()
                if (!merged.has(k)) merged.put(k, value.get(k))
            }
            out.records[key] = merged
        }
        return out
    }
}

/* ================= 格式化小工具 ================= */

fun levelText(level: Int): String = when (level) {
    1 -> "一级"
    2 -> "二级"
    3 -> "三级"
    else -> "未收入"
}

private fun pad2(n: Int): String = if (n < 10) "0$n" else "$n"

fun formatDateTime(at: Long): String =
    SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault()).format(Date(at))

fun formatDate(at: Long): String =
    SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date(at))

fun formatClock(at: Long): String =
    SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(at))

fun reportFileName(ext: String, at: Long): String =
    "字苗-查字记录-${formatDate(at)}.$ext"

fun backupFileName(at: Long): String =
    "字苗-备份-${formatDate(at)}.json"

private fun localDayStart(at: Long): Long {
    val c = Calendar.getInstance()
    c.timeInMillis = at
    c.set(Calendar.HOUR_OF_DAY, 0)
    c.set(Calendar.MINUTE, 0)
    c.set(Calendar.SECOND, 0)
    c.set(Calendar.MILLISECOND, 0)
    return c.timeInMillis
}

private fun shiftDays(at: Long, days: Int): Long {
    val c = Calendar.getInstance()
    c.timeInMillis = at
    c.add(Calendar.DAY_OF_MONTH, days)
    return c.timeInMillis
}

private fun dayTitle(day: Long, now: Long): String {
    val today = localDayStart(now)
    if (day == today) return "今天"
    if (day == shiftDays(today, -1)) return "昨天"
    val d = Calendar.getInstance().apply { timeInMillis = day }
    val n = Calendar.getInstance().apply { timeInMillis = now }
    return if (d.get(Calendar.YEAR) == n.get(Calendar.YEAR)) {
        "${d.get(Calendar.MONTH) + 1}月${d.get(Calendar.DAY_OF_MONTH)}日"
    } else {
        "${d.get(Calendar.YEAR)}年${d.get(Calendar.MONTH) + 1}月${d.get(Calendar.DAY_OF_MONTH)}日"
    }
}

private fun csvEscape(s: String): String {
    if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
        return "\"" + s.replace("\"", "\"\"") + "\""
    }
    return s
}

/** 一个汉字：BMP 占 1 个 UTF-16 单元，扩展 B 及以后是代理对（2 个） */
private fun isSingleChar(s: String): Boolean {
    if (s.isEmpty()) return false
    val cp = s.codePointAt(0)
    return if (cp > 0xFFFF) s.length == 2 else s.length == 1
}
