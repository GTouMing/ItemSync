package github.gtouming.itemsync_app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "github.gtouming.itemsync/platform"
        private const val REQ_MANAGE_STORAGE = 4101
        private const val REQ_PICK_DIRECTORY = 4102
    }

    private var pendingPickResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startForegroundSync" -> {
                        val intent = Intent(this, SyncForegroundService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(null)
                    }
                    "stopForegroundSync" -> {
                        stopService(Intent(this, SyncForegroundService::class.java))
                        result.success(null)
                    }
                    "pickDirectory" -> handlePickDirectory(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun handlePickDirectory(result: MethodChannel.Result) {
        // 若存在未结束的旧选择回调，先正常结束避免 Dart 侧永久挂起
        pendingPickResult?.success(null)
        pendingPickResult = result

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            !Environment.isExternalStorageManager()
        ) {
            launchAllFilesPermissionSettings()
            return
        }
        launchSystemDirectoryPicker()
    }

    private fun launchAllFilesPermissionSettings() {
        try {
            val intent = Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:$packageName")
            )
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_MANAGE_STORAGE)
        } catch (_: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                @Suppress("DEPRECATION")
                startActivityForResult(fallback, REQ_MANAGE_STORAGE)
            } catch (e: Exception) {
                finishPickWithError(
                    "STORAGE_PERMISSION_DENIED",
                    "无法打开“所有文件访问权限”设置页：${e.message}"
                )
            }
        }
    }

    private fun launchSystemDirectoryPicker() {
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                )
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_DIRECTORY)
        } catch (e: Exception) {
            finishPickWithError("PICKER_UNAVAILABLE", "无法打开系统目录选择器：${e.message}")
        }
    }

    @Deprecated("Uses Activity result bridge for minimal FlutterActivity without extra plugins")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQ_MANAGE_STORAGE -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                    Environment.isExternalStorageManager()
                ) {
                    launchSystemDirectoryPicker()
                } else {
                    finishPickWithError(
                        "STORAGE_PERMISSION_DENIED",
                        "未授予“所有文件访问权限”，无法直接同步共享存储目录"
                    )
                }
            }
            REQ_PICK_DIRECTORY -> {
                if (resultCode != Activity.RESULT_OK || data?.data == null) {
                    finishPickSuccess(null)
                    return
                }
                val treeUri = data.data!!
                val resolved = resolveTreeUriToPath(treeUri)
                if (resolved == null) {
                    finishPickWithError(
                        "UNSUPPORTED_DIRECTORY",
                        "所选目录不是本机物理存储路径，请选择手机内部存储或 SD 卡中的文件夹"
                    )
                    return
                }
                val dir = File(resolved)
                if (!dir.exists() || !dir.isDirectory) {
                    finishPickWithError("UNSUPPORTED_DIRECTORY", "无法访问所选目录：$resolved")
                    return
                }
                finishPickSuccess(dir.absolutePath)
            }
        }
    }

    private fun resolveTreeUriToPath(treeUri: Uri): String? {
        if (treeUri.authority != "com.android.externalstorage.documents") {
            return null
        }
        val docId = try {
            DocumentsContract.getTreeDocumentId(treeUri)
        } catch (_: Exception) {
            return null
        }
        val split = docId.split(":", limit = 2)
        val volume = split[0]
        val relPath = if (split.size > 1) split[1].trimStart('/') else ""

        val primaryRoot = Environment.getExternalStorageDirectory().absolutePath
        return when {
            volume.equals("primary", ignoreCase = true) -> {
                if (relPath.isEmpty()) primaryRoot else "$primaryRoot/$relPath"
            }
            volume.equals("home", ignoreCase = true) -> {
                val docs = "$primaryRoot/Documents"
                if (relPath.isEmpty()) docs else "$docs/$relPath"
            }
            volume.isNotEmpty() -> {
                val storageRoot = "/storage/$volume"
                if (relPath.isEmpty()) storageRoot else "$storageRoot/$relPath"
            }
            else -> null
        }
    }

    private fun finishPickSuccess(path: String?) {
        val pending = pendingPickResult
        pendingPickResult = null
        pending?.success(path)
    }

    private fun finishPickWithError(code: String, message: String) {
        val pending = pendingPickResult
        pendingPickResult = null
        pending?.error(code, message, null)
    }
}
