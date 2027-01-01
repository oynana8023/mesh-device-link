package com.devicemesh.mobile

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.util.Log
import java.io.File

/**
 * 接收目录（SAF）：把收到的文件直接落到用户在系统文件选择器里挑的文件夹。
 *
 * 为什么必须走 SAF：Android 10 起分区存储，应用拿不到外部存储的裸路径权限，
 * 「下载到相册 / 微信接收目录」这类需求只有 `ACTION_OPEN_DOCUMENT_TREE` 一条
 * 正路。用户选的树 URI 带持久化授权，重启后仍可写。
 *
 * 落盘策略与内部收件箱一致：路径段逐级建目录（同名目录复用，不另建 `xxx (1)`），
 * 文件名撞车时交给系统 `createDocument` 自动加序号——**不覆盖**已有文件。
 */
object IncomingDirSaf {
  private const val TAG = "MeshSafInbox"
  const val PREFS = "devicemesh_prefs"
  const val KEY_URI = "incoming_saf_uri"

  /** 拉起系统文件夹选择器（调用方负责 startActivityForResult）。 */
  fun pickerIntent(): Intent =
    Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
      addFlags(
        Intent.FLAG_GRANT_READ_URI_PERMISSION or
          Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
          Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
      )
    }

  /** 记住用户选的树，并尝试把它转成持久化授权。 */
  fun save(context: Context, tree: Uri): Boolean {
    var persisted = true
    try {
      context.contentResolver.takePersistableUriPermission(
        tree,
        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
      )
    } catch (e: SecurityException) {
      // 有些 ROM（或已记过授权）会抛，写不进去就当「本次会话可用」，如实回 false。
      Log.w(TAG, "持久化接收目录授权失败", e)
      persisted = false
    }
    prefs(context).edit().putString(KEY_URI, tree.toString()).apply()
    return persisted
  }

  fun clear(context: Context) {
    val stored = storedUri(context)
    prefs(context).edit().remove(KEY_URI).apply()
    if (stored != null) {
      try {
        context.contentResolver.releasePersistableUriPermission(
          stored,
          Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        )
      } catch (_: Exception) {
        // 没持有就无所谓，忽略。
      }
    }
  }

  fun storedUri(context: Context): Uri? {
    val raw = prefs(context).getString(KEY_URI, null) ?: return null
    return try {
      Uri.parse(raw)
    } catch (_: Exception) {
      null
    }
  }

  /** 目录信息（展示用）：uri / 名称 / 是否还能写。 */
  fun info(context: Context): Map<String, Any?> {
    val uri = storedUri(context)
    if (uri == null) return mapOf("configured" to false)
    val name = displayNameOf(context, uri)
    val writable = canWrite(context, uri)
    return mapOf(
      "configured" to true,
      "uri" to uri.toString(),
      "name" to (name ?: "已选文件夹"),
      "writable" to writable,
    )
  }

  /**
   * 把一个已收完的文件复制进接收目录，返回落盘后的显示路径。
   *
   * `relPath` 是本机收件箱内的相对路径（形如 `photos/2024/a.jpg`）：目录层级照搬，
   * 顶层目录名取接收目录自身的名字，方便用户看清「这批文件是哪次传的」。
   * 失败一律抛异常，由调用方如实回错误原因，不做静默吞掉。
   */
  fun export(context: Context, source: File, relPath: String): String {
    val treeUri = storedUri(context)
      ?: throw IllegalStateException("还没有选择接收目录")
    if (!source.exists()) throw IllegalStateException("源文件不存在：${source.name}")
    val resolver = context.contentResolver
    val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
    val rootUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)

    val segments = relPath.replace('\\', '/')
      .split('/')
      .map { it.trim() }
      .filter { it.isNotEmpty() && it != "." && it != ".." && !it.contains(':') }
    val fileName = segments.lastOrNull()?.let { sanitize(it) } ?: sanitize(source.name)
    val dirNames = segments.dropLast(1).map { sanitize(it) }
    // 限深：与内部收件箱同口径（最多 4 层目录）。
    val dirs = if (dirNames.size > 4) dirNames.take(4) else dirNames

    var parentUri = rootUri
    var displayPath = displayNameOf(context, treeUri) ?: "接收目录"
    for (name in dirs) {
      parentUri = findOrCreateDir(context, treeUri, parentUri, name)
      displayPath = "$displayPath/$name"
    }

    val mime = mimeOf(fileName)
    // mime 必须显式给：传空串时部分 ROM 会建出「无类型文档」，媒体库扫不到。
    val created = DocumentsContract.createDocument(resolver, parentUri, mime, fileName)
      ?: throw IllegalStateException("接收目录里建不了文件：$fileName")
    resolver.openOutputStream(created, "w")?.use { out ->
      source.inputStream().use { input ->
        input.copyTo(out, 64 * 1024)
      }
    } ?: throw IllegalStateException("打不开接收目录里的文件：$fileName")
    val finalName = displayNameOf(context, created) ?: fileName
    return "$displayPath/$finalName".also { Log.i(TAG, "已导出到 $it（mime=$mime）") }
  }

  private fun findOrCreateDir(
    context: Context,
    treeUri: Uri,
    parentUri: Uri,
    name: String,
  ): Uri {
    val resolver = context.contentResolver
    val parentDocId = DocumentsContract.getDocumentId(parentUri)
    val childrenUri =
      DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
    val projection = arrayOf(
      DocumentsContract.Document.COLUMN_DOCUMENT_ID,
      DocumentsContract.Document.COLUMN_DISPLAY_NAME,
      DocumentsContract.Document.COLUMN_MIME_TYPE,
    )
    try {
      resolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
        while (cursor.moveToNext()) {
          val displayName = cursor.getString(1) ?: continue
          val mime = cursor.getString(2) ?: continue
          if (mime != DocumentsContract.Document.MIME_TYPE_DIR) continue
          if (!displayName.equals(name, ignoreCase = true)) continue
          return DocumentsContract.buildDocumentUriUsingTree(treeUri, cursor.getString(0))
        }
      }
    } catch (e: Exception) {
      Log.w(TAG, "枚举接收目录子项失败，直接新建", e)
    }
    return DocumentsContract.createDocument(
      resolver, parentUri, DocumentsContract.Document.MIME_TYPE_DIR, name
    ) ?: throw IllegalStateException("接收目录里建不了子目录：$name")
  }

  private fun displayNameOf(context: Context, uri: Uri): String? = try {
    context.contentResolver.query(
      uri, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null
    )?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
  } catch (_: Exception) {
    null
  }

  private fun canWrite(context: Context, uri: Uri): Boolean = try {
    val docId = DocumentsContract.getTreeDocumentId(uri)
    val docUri = DocumentsContract.buildDocumentUriUsingTree(uri, docId)
    context.contentResolver.query(
      docUri,
      arrayOf(DocumentsContract.Document.COLUMN_FLAGS),
      null, null, null
    )?.use { cursor ->
      if (!cursor.moveToFirst()) return@use false
      val flags = cursor.getInt(0)
      (flags and DocumentsContract.Document.FLAG_DIR_SUPPORTS_CREATE) != 0
    } ?: false
  } catch (_: Exception) {
    false
  }

  /** 文件名清洗：SAF 里同样不允许分隔符与危险字符。 */
  private fun sanitize(raw: String): String {
    val cleaned = raw.replace('\\', '_').replace('/', '_')
      .filter { it.code >= 0x20 && it.code != 0x7F }
      .trim()
    val safe = if (cleaned == "." || cleaned == ".." || cleaned.isEmpty()) {
      "received.bin"
    } else {
      cleaned
    }
    return if (safe.length > 120) safe.substring(0, 120) else safe
  }

  private fun mimeOf(name: String): String {
    val ext = name.substringAfterLast('.', "").lowercase()
    return when (ext) {
      "jpg", "jpeg" -> "image/jpeg"
      "png" -> "image/png"
      "gif" -> "image/gif"
      "webp" -> "image/webp"
      "mp4" -> "video/mp4"
      "mkv" -> "video/x-matroska"
      "mp3" -> "audio/mpeg"
      "wav" -> "audio/wav"
      "m4a" -> "audio/mp4"
      "pdf" -> "application/pdf"
      "txt" -> "text/plain"
      "apk" -> "application/vnd.android.package-archive"
      "zip" -> "application/zip"
      else -> "application/octet-stream"
    }
  }

  private fun prefs(context: Context) =
    context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
