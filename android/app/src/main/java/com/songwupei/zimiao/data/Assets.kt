package com.songwupei.zimiao.data

import android.content.Context
import kotlinx.serialization.json.Json

object Assets {
    val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        coerceInputValues = true
    }

    fun text(context: Context, path: String): String =
        context.assets.open(path).bufferedReader(Charsets.UTF_8).use { it.readText() }
}
