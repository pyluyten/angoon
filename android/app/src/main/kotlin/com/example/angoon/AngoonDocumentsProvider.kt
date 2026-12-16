package com.example.angoon

import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import android.system.Os
import android.system.OsConstants
import android.util.Base64
import java.io.File
import java.io.FileNotFoundException
import java.util.UUID

private const val ROOT = "angoon"
private const val MARKDOWN = "text/markdown"
private const val BASE64 = Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP
private val rootColumns = arrayOf(Root.COLUMN_ROOT_ID, Root.COLUMN_DOCUMENT_ID,
    Root.COLUMN_TITLE, Root.COLUMN_ICON, Root.COLUMN_FLAGS, Root.COLUMN_MIME_TYPES)
private val documentColumns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
    Document.COLUMN_MIME_TYPE, Document.COLUMN_FLAGS, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED)

private fun unavailable(): Nothing = throw FileNotFoundException("Document unavailable")
private fun File.mode() = try { Os.lstat(path).st_mode } catch (_: android.system.ErrnoException) { 0 }
private fun File.directory() = OsConstants.S_ISDIR(mode())
private fun visible(name: String) = name.isNotEmpty() && !name.startsWith('.') &&
    name.none { it == '/' || it == '\u0000' || it.isISOControl() }

private data class Entry(val id: String, val name: String, val file: File?, val directory: Boolean) {
    fun child(part: String): Entry? {
        if (!directory || file == null || !visible(part)) return null
        val child = File(file, part)
        val mode = child.mode()
        val dir = OsConstants.S_ISDIR(mode)
        if (!dir && !(OsConstants.S_ISREG(mode) && part.endsWith(".md", ignoreCase = true))) return null
        return Entry("$id/$part", part, child, dir)
    }
}

class AngoonDocumentsProvider : DocumentsProvider() {
    companion object {
        private fun uri(ctx: Context) =
            DocumentsContract.buildDocumentUri("${ctx.packageName}.documents", ROOT)

        fun changed(ctx: Context) = ctx.contentResolver.notifyChange(uri(ctx), null, false)

        // Keep identifiers out of the worktree. A fresh clone never inherits
        // access granted to an earlier checkout with the same display name.
        fun prepareClone(home: File) {
            check(!File(home, "notes").exists())
            val marker = File(home, "document-id")
            val temp = File.createTempFile("document-id-", ".tmp", home)
            try {
                temp.writeText(UUID.randomUUID().toString())
                check(temp.renameTo(marker))
            } finally {
                temp.delete()
            }
        }
    }

    private val app get() = requireNotNull(context)
    private val top = Entry(ROOT, "Angoon", null, true)
    override fun onCreate() = true

    private fun books(): List<Entry> = buildList {
        val profile = app.noBackupFilesDir.canonicalFile
        val local = File(profile, "local")
        if (local.directory()) add(Entry("local", "Local notebook", local, true))
        fun checkout(home: File, key: String, title: String) {
            val notes = File(home, "notes")
            if (!notes.directory() || !File(notes, ".git").directory()) return
            val marker = File(home, "document-id")
            val token = if (marker.exists()) {
                if (!OsConstants.S_ISREG(marker.mode())) return
                runCatching { UUID.fromString(marker.readText()).toString() }.getOrNull() ?: return
            } else "original"
            add(Entry("git:$key:$token", title, notes, true))
        }
        checkout(profile, "legacy", "Git repository")
        val parent = File(profile, "repositories")
        if (!parent.directory()) return@buildList
        for (home in parent.listFiles().orEmpty().sortedBy { it.name }) {
            if (!home.directory() || home.name.length !in 1..128) continue
            val title = try {
                Base64.decode(home.name, BASE64).toString(Charsets.UTF_8)
            } catch (_: IllegalArgumentException) { continue }
            if (Base64.encodeToString(title.toByteArray(), BASE64) != home.name ||
                title.isBlank() || '/' in title || '\\' in title || title.any { it.isISOControl() } ||
                title in setOf(".", "..", "Carnet local", "Dépôt Git")) continue
            checkout(home, "named:${home.name}", title)
        }
    }

    private fun resolve(id: String): Entry {
        if (id == ROOT) return top
        val parts = id.split('/')
        var entry = books().firstOrNull { it.id == parts.first() } ?: unavailable()
        for (part in parts.drop(1)) entry = entry.child(part) ?: unavailable()
        return entry
    }

    override fun queryRoots(projection: Array<out String>?): Cursor {
        val cursor = MatrixCursor(projection ?: rootColumns)
        cursor.newRow()
            .add(Root.COLUMN_ROOT_ID, ROOT)
            .add(Root.COLUMN_DOCUMENT_ID, ROOT)
            .add(Root.COLUMN_TITLE, "Angoon")
            .add(Root.COLUMN_ICON, app.applicationInfo.icon)
            .add(Root.COLUMN_FLAGS, Root.FLAG_SUPPORTS_IS_CHILD)
            .add(Root.COLUMN_MIME_TYPES, MARKDOWN)
        return cursor
    }

    private fun documents(projection: Array<out String>?, entries: List<Entry>): Cursor {
        val cursor = MatrixCursor(projection ?: documentColumns)
        for (item in entries) {
            cursor.newRow()
                .add(Document.COLUMN_DOCUMENT_ID, item.id)
                .add(Document.COLUMN_DISPLAY_NAME, item.name)
                .add(Document.COLUMN_MIME_TYPE, if (item.directory) Document.MIME_TYPE_DIR else MARKDOWN)
                .add(Document.COLUMN_FLAGS, if (item.id == ROOT) Document.FLAG_DIR_BLOCKS_OPEN_DOCUMENT_TREE else 0)
                .add(Document.COLUMN_SIZE, if (item.directory) null else item.file?.length())
                .add(Document.COLUMN_LAST_MODIFIED, item.file?.lastModified())
        }
        cursor.setNotificationUri(app.contentResolver, uri(app))
        return cursor
    }

    override fun queryDocument(documentId: String, projection: Array<out String>?) =
        documents(projection, listOf(resolve(documentId)))

    override fun queryChildDocuments(parentDocumentId: String, projection: Array<out String>?,
        sortOrder: String?): Cursor {
        val parent = resolve(parentDocumentId)
        if (!parent.directory) unavailable()
        val children = if (parent == top) books() else
            parent.file!!.list().orEmpty().mapNotNull { parent.child(it) }
        return documents(projection, children)
    }

    override fun isChildDocument(parentDocumentId: String, documentId: String): Boolean {
        return try {
            val parent = resolve(parentDocumentId)
            val child = resolve(documentId)
            parent.directory && child != top &&
                (parent == top || child.id.startsWith("${parent.id}/"))
        } catch (_: FileNotFoundException) { false }
    }

    override fun openDocument(documentId: String, mode: String,
        signal: CancellationSignal?): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("Read only")
        signal?.throwIfCanceled()
        val entry = resolve(documentId)
        val file = entry.file ?: unavailable()
        if (entry.directory) unavailable()
        // Check the descriptor itself too, in case a checkout replaced a
        // directory or a symlink between listing and opening the document.
        try {
            val fd = Os.open(file.path, OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW or
                OsConstants.O_CLOEXEC or OsConstants.O_NONBLOCK, 0)
            try {
                if (!OsConstants.S_ISREG(Os.fstat(fd).st_mode)) unavailable()
                val result = ParcelFileDescriptor.dup(fd)
                try {
                    if (Os.readlink("/proc/self/fd/${result.fd}") != file.path ||
                        resolve(documentId).file != file) unavailable()
                    return result
                } catch (e: Exception) {
                    result.close()
                    throw e
                }
            } finally { Os.close(fd) }
        } catch (_: android.system.ErrnoException) { unavailable() }
    }
}
