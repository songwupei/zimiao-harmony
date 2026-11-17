package com.songwupei.zimiao.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** 字形坐标系：Make Me a Hanzi 的 1024×1024，y 轴朝上 */
const val GLYPH_SIZE = 1024f
/** 字面中心比几何中心低 113（见 GlyphTransform） */
const val GLYPH_OFFSET_Y = 113f

@Serializable
data class CharStrokeData(
    val strokes: List<String> = emptyList(),
    val medians: List<List<List<Double>>> = emptyList(),
)

@Serializable
data class DictPack(
    val count: Int,
    val chars: List<String>,
    val pinyin: List<String>,
    val pinyinSearch: List<String>,
    val radicals: List<String>,
    val radicalMains: List<String>? = null,
    val radicalSources: String? = null,
    val strokeCounts: List<Int>,
    val hasStrokes: List<Int>,
    val tghz: String? = null,
)

@Serializable
data class DictManifest(
    val base: Int,
    val strokes: Int,
    val extA: Int,
    val extB: Int,
    val tier1: Int,
    val tier2: Int,
)

@Serializable
data class ShardJson(
    val base: Int,
    val chars: List<String>,
    val data: List<CharStrokeData>,
)

@Serializable
data class LexiconJson(
    val count: Int,
    val chars: List<String>,
    val pinyin: List<String>,
    val glosses: List<String>,
    val words: List<List<String>>,
)

@Serializable
data class PoemLine(
    val text: String,
    val title: String,
    val author: String,
    val dynasty: String = "",
    val poemId: String = "",
)

@Serializable
data class PoemJson(
    val count: Int,
    val chars: List<String>,
    val lines: List<List<PoemLine>>,
)

@Serializable
data class VariantForm(
    val char: String,
    val status: String = "",
    val level: String? = null,
)

@Serializable
data class VariantEntry(
    val standard: String,
    val level: Int = 0,
    val cnTrad: List<VariantForm> = emptyList(),
    val cnVariants: List<VariantForm> = emptyList(),
    val cnAliases: List<VariantForm> = emptyList(),
    val twStandard: List<VariantForm> = emptyList(),
    val twShared: Boolean = false,
    val conflict: String = "",
    val status: String = "",
)

@Serializable
data class TwOnly(
    val char: String,
    val note: String = "",
)

@Serializable
data class VariantRegionJson(
    val version: Int = 1,
    val count: Int,
    val entries: List<VariantEntry>,
    val twOnly: List<TwOnly> = emptyList(),
)

/** 旧数据回退（variants.json，2,595 组） */
@Serializable
data class VariantLegacyJson(
    val version: Int = 1,
    val count: Int,
    val pairs: List<List<String>>,
    val traditionalOnly: List<List<String>> = emptyList(),
)

/** traditional-library.json：chars 每行是混合类型数组，用 org.json 手工解析 */
data class TraditionalChar(
    val char: String,
    val cnRoles: List<String>,
    val twRoles: List<String>,
    val twVariantMember: Boolean,
    val charsets: List<String>,
    val simplifiedCn: List<String>,
    val simplifiedTw: List<String>,
    val hasGloss: Boolean,
)

data class TraditionalSupplement(
    val char: String,
    val codepoint: String,
    val pinyin: String,
    val bopomofo: String,
    val strokeCount: Int,
    val radical: String,
    val reason: String,
)

/** 一条查字记录：同一个字只留一条，再看就更新时间和次数 */
data class LookupRecord(
    val char: String,
    val at: Long,
    val count: Int,
)

data class HistoryMeta(
    val pinyin: String,
    val radical: String,
    val strokes: Int,
    val level: Int,
)

data class HistoryRow(
    val index: Int,
    val char: String,
    val at: Long,
    val count: Int,
    val pinyin: String,
    val radical: String,
    val strokes: Int,
    val level: Int,
    val known: Boolean,
)

data class HistoryGroup(
    val key: String,
    val title: String,
    val rows: List<HistoryRow>,
)

/** 备份里本应用不认识、但要原样带回去的字段（R10） */
class BackupKeep(
    val payload: org.json.JSONObject = org.json.JSONObject(),
    val records: HashMap<String, org.json.JSONObject> = HashMap(),
)

data class MergeResult(
    val records: List<LookupRecord>,
    val added: Int,
    val updated: Int,
    val dropped: Int,
)

data class ParseResult(
    val ok: Boolean,
    val records: List<LookupRecord> = emptyList(),
    val keep: BackupKeep = BackupKeep(),
    val error: String = "",
    val added: Int = 0,
    val updated: Int = 0,
    val dropped: Int = 0,
)
