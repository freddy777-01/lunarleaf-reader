package com.lunarleaf.reader

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.Environment
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.KeyEvent
import android.view.WindowManager
import android.webkit.MimeTypeMap
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import kotlin.math.sqrt

class MainActivity : FlutterActivity(), SensorEventListener {
    private val channelName = "com.lunarleaf/hardware_controls"
    private val storageChannelName = "com.lunarleaf/storage_permissions"
    private val dictionaryChannelName = "com.lunarleaf/dictionary_apps"
    private val oauthRedirectChannelName = "com.lunarleaf/oauth_redirect"
    private val biometricChannelName = "com.lunarleaf/biometrics"
    private val externalFileChannelName = "com.lunarleaf/external_file"
    private val homeWidgetChannelName = "com.lunarleaf/home_widgets"
    private val appUpdaterChannelName = "com.lunarleaf/app_updater"
    private val legacyStorageRequestCode = 9401

    private var methodChannel: MethodChannel? = null
    private var oauthRedirectChannel: MethodChannel? = null
    private var externalFileChannel: MethodChannel? = null
    private var pendingOAuthRedirectUrl: String? = null
    private var pendingExternalLaunch: String? = null
    private var interceptVolumeKeys: Boolean = false
    private var shakeEnabled: Boolean = false
    private var sensorManager: SensorManager? = null
    private var lastShakeTimestampMs: Long = 0L

    private var pendingAllFilesResult: MethodChannel.Result? = null
    private var awaitingManageStorageSettings: Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "setVolumeKeyIntercept" -> {
                    interceptVolumeKeys = (call.arguments as? Boolean) ?: false
                    result.success(null)
                }
                "setShakeToSpeakEnabled" -> {
                    val enabled = (call.arguments as? Boolean) ?: false
                    updateShakeSensor(enabled)
                    result.success(null)
                }
                "setKeepScreenOn" -> {
                    val keepOn = (call.arguments as? Boolean) ?: false
                    runOnUiThread {
                        if (keepOn) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAllFilesAccess" -> result.success(hasAllFilesAccess())
                    "requestAllFilesAccess" -> requestAllFilesAccess(result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, dictionaryChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstalledDictionaryApps" -> result.success(getInstalledDictionaryApps())
                    "openInDictionaryApp" -> {
                        val args = call.arguments as? Map<*, *>
                        val text = (args?.get("text") as? String)?.trim() ?: ""
                        val pkg = args?.get("packageName") as? String
                        val activity = args?.get("activityName") as? String
                        val action = args?.get("action") as? String ?: Intent.ACTION_PROCESS_TEXT
                        result.success(openInDictionaryApp(text, pkg, activity, action))
                    }
                    "shareTextToApp" -> {
                        val text = (call.arguments as? String)?.trim() ?: ""
                        result.success(shareTextToApp(text))
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, biometricChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canCheckBiometrics" -> result.success(canCheckBiometrics())
                    "authenticate" -> {
                        val args = call.arguments as? Map<*, *>
                        val reason = (args?.get("reason") as? String)
                            ?: "Authenticate to unlock LunarLeaf Reader"
                        authenticateBiometrics(reason, result)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, homeWidgetChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateWidgets" -> {
                        val args = call.arguments as? Map<*, *>
                        val payloadJson = args?.get("payloadJson") as? String
                        if (payloadJson != null) {
                            val prefs = getSharedPreferences(
                                HomeWidgetPrefs.PREFS_NAME,
                                Context.MODE_PRIVATE
                            )
                            prefs.edit()
                                .putString(HomeWidgetPrefs.KEY_SNAPSHOT_JSON, payloadJson)
                                .apply()
                            RecentBooksWidgetProvider.updateAll(this)
                            ReadingStreakWidgetProvider.updateAll(this)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        oauthRedirectChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, oauthRedirectChannelName)
        oauthRedirectChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingRedirectUrl" -> {
                    val url = pendingOAuthRedirectUrl
                    pendingOAuthRedirectUrl = null
                    result.success(url)
                }
                else -> result.notImplemented()
            }
        }

        externalFileChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, externalFileChannelName)
        externalFileChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingExternalLaunch" -> {
                    val payload = pendingExternalLaunch
                    pendingExternalLaunch = null
                    result.success(payload)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appUpdaterChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceInfo" -> result.success(getAppUpdaterDeviceInfo())
                    "openUnknownSourcesSettings" -> result.success(openUnknownSourcesSettings())
                    "installApk" -> {
                        val args = call.arguments as? Map<*, *>
                        val filePath = (args?.get("filePath") as? String)?.trim() ?: ""
                        result.success(installDownloadedApk(filePath))
                    }
                    else -> result.notImplemented()
                }
            }

        handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(incomingIntent: Intent?) {
        val data = incomingIntent?.data ?: return
        if (data.scheme == "lunarleaf") {
            if (data.host == "oauth") {
                val uriStr = data.toString()
                pendingOAuthRedirectUrl = uriStr
                runOnUiThread {
                    oauthRedirectChannel?.invokeMethod("onOAuthRedirect", uriStr)
                }
                return
            }
            if (data.host == "open-book" || data.host == "stats") {
                val uriStr = data.toString()
                pendingExternalLaunch = uriStr
                runOnUiThread {
                    externalFileChannel?.invokeMethod("onExternalLaunch", uriStr)
                }
                return
            }
        }

        if (incomingIntent.action == Intent.ACTION_VIEW) {
            val localPath = resolveIncomingBookPath(data, incomingIntent.type) ?: return
            pendingExternalLaunch = localPath
            runOnUiThread {
                externalFileChannel?.invokeMethod("onExternalLaunch", localPath)
            }
        }
    }

    private fun resolveIncomingBookPath(uri: Uri, mimeType: String?): String? {
        if (uri.scheme == "file") {
            val path = uri.path ?: return null
            val f = File(path)
            if (f.exists() && f.canRead()) return f.absolutePath
        }
        return try {
            var fileName = queryDisplayName(uri)
            if (fileName.isNullOrBlank()) {
                val ext = mimeType?.let {
                    MimeTypeMap.getSingleton().getExtensionFromMimeType(it)
                } ?: "epub"
                fileName = "imported_${System.currentTimeMillis()}.$ext"
            }
            val safeName = fileName.replace(Regex("[^a-zA-Z0-9._\\- ]"), "_")
            val destDir = File(filesDir, "imported_external")
            if (!destDir.exists()) destDir.mkdirs()
            val destFile = File(destDir, safeName)
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(destFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            destFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) cursor.getString(idx) else null
                    } else null
                } ?: uri.lastPathSegment
        } catch (_: Exception) {
            uri.lastPathSegment
        }
    }

    private fun canCheckBiometrics(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val bm = getSystemService(BiometricManager::class.java) ?: return false
                @Suppress("DEPRECATION")
                bm.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun authenticateBiometrics(reason: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.success(false)
            return
        }
        runOnUiThread {
            try {
                var replied = false
                val prompt = BiometricPrompt.Builder(this)
                    .setTitle("LunarLeaf Reader")
                    .setSubtitle(reason)
                    .setNegativeButton(
                        "Use Passcode",
                        mainExecutor
                    ) { _, _ ->
                        if (!replied) {
                            replied = true
                            result.success(false)
                        }
                    }
                    .build()

                prompt.authenticate(
                    CancellationSignal(),
                    mainExecutor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(
                            authResult: BiometricPrompt.AuthenticationResult
                        ) {
                            if (!replied) {
                                replied = true
                                result.success(true)
                            }
                        }

                        override fun onAuthenticationError(
                            errorCode: Int,
                            errString: CharSequence
                        ) {
                            if (!replied) {
                                replied = true
                                result.success(false)
                            }
                        }
                    }
                )
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    private fun queryActivitiesCompat(intent: Intent): List<ResolveInfo> {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.queryIntentActivities(
                    intent,
                    PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private val actionDefine = "android.intent.action.DEFINE"

    private fun getInstalledDictionaryApps(): List<Map<String, String>> {
        val candidates = listOf(
            "colordict.intent.action.SEARCH" to Intent("colordict.intent.action.SEARCH"),
            actionDefine to Intent(actionDefine).setType("text/plain"),
            "aard2.lookup" to Intent("aard2.lookup"),
            Intent.ACTION_PROCESS_TEXT to Intent(Intent.ACTION_PROCESS_TEXT).setType("text/plain"),
        )

        val seen = LinkedHashMap<String, Map<String, String>>()
        for ((actionName, intent) in candidates) {
            val matches = queryActivitiesCompat(intent)
            for (info in matches) {
                val act = info.activityInfo ?: continue
                if (act.packageName == packageName) continue
                val label = info.loadLabel(packageManager).toString().trim()
                    .takeIf { it.isNotEmpty() } ?: act.packageName
                val key = "${act.packageName}|${label.lowercase()}"
                if (seen.containsKey(key)) continue
                seen[key] = mapOf(
                    "label" to label,
                    "packageName" to act.packageName,
                    "activityName" to act.name,
                    "action" to actionName,
                )
            }
        }

        val dictKeywords = listOf("dict", "defin", "lexicon", "word", "thesaur", "oxford", "merriam", "translat", "wiki")
        return seen.values.sortedWith(
            compareBy<Map<String, String>> { app ->
                val action = app["action"] ?: ""
                val lower = (app["label"] ?: "").lowercase()
                when {
                    action == "colordict.intent.action.SEARCH" ||
                        action == actionDefine ||
                        action == "aard2.lookup" -> 0
                    dictKeywords.any { lower.contains(it) } -> 1
                    else -> 2
                }
            }.thenBy { (it["label"] ?: "").lowercase() }
        )
    }

    private fun openInDictionaryApp(
        text: String,
        pkg: String?,
        activity: String?,
        action: String
    ): Boolean {
        if (text.isEmpty() || pkg.isNullOrEmpty() || activity.isNullOrEmpty()) return false
        return try {
            val intent = when (action) {
                "colordict.intent.action.SEARCH" -> Intent("colordict.intent.action.SEARCH").apply {
                    putExtra("EXTRA_QUERY", text)
                    putExtra("EXTRA_FULLSCREEN", false)
                }
                actionDefine -> Intent(actionDefine).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                "aard2.lookup" -> Intent("aard2.lookup").apply {
                    putExtra(Intent.EXTRA_TEXT, text)
                    putExtra("query", text)
                }
                else -> Intent(Intent.ACTION_PROCESS_TEXT).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_PROCESS_TEXT, text)
                    putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true)
                }
            }
            intent.component = ComponentName(pkg, activity)
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun shareTextToApp(text: String): Boolean {
        if (text.isEmpty()) return false
        return try {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
            }
            val chooser = Intent.createChooser(send, "Look up \"$text\" in...")
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun hasAllFilesAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestAllFilesAccess(result: MethodChannel.Result) {
        if (hasAllFilesAccess()) {
            result.success(true)
            return
        }
        pendingAllFilesResult?.success(hasAllFilesAccess())
        pendingAllFilesResult = result

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            awaitingManageStorageSettings = true
            try {
                val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION)
                intent.data = Uri.parse("package:$packageName")
                startActivity(intent)
            } catch (_: Exception) {
                try {
                    val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                    startActivity(fallback)
                } catch (_: Exception) {
                    awaitingManageStorageSettings = false
                    pendingAllFilesResult?.success(false)
                    pendingAllFilesResult = null
                }
            }
        } else {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                legacyStorageRequestCode
            )
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == legacyStorageRequestCode) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingAllFilesResult?.success(granted)
            pendingAllFilesResult = null
        }
    }

    private fun updateShakeSensor(enabled: Boolean) {
        if (shakeEnabled == enabled) return
        shakeEnabled = enabled
        val sm = sensorManager ?: return
        if (enabled) {
            val accel = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            if (accel != null) {
                sm.registerListener(this, accel, SensorManager.SENSOR_DELAY_UI)
            }
        } else {
            sm.unregisterListener(this)
        }
    }

    override fun onPause() {
        super.onPause()
        sensorManager?.unregisterListener(this)
    }

    override fun onResume() {
        super.onResume()
        if (awaitingManageStorageSettings) {
            awaitingManageStorageSettings = false
            pendingAllFilesResult?.success(hasAllFilesAccess())
            pendingAllFilesResult = null
        }
        if (shakeEnabled) {
            val accel = sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            if (accel != null) {
                sensorManager?.registerListener(this, accel, SensorManager.SENSOR_DELAY_UI)
            }
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (!shakeEnabled || event.sensor.type != Sensor.TYPE_ACCELEROMETER) return
        val gX = event.values[0] / SensorManager.GRAVITY_EARTH
        val gY = event.values[1] / SensorManager.GRAVITY_EARTH
        val gZ = event.values[2] / SensorManager.GRAVITY_EARTH
        val gForce = sqrt((gX * gX + gY * gY + gZ * gZ).toDouble())
        val now = System.currentTimeMillis()
        if (gForce > 2.35 && now - lastShakeTimestampMs > 1500L) {
            lastShakeTimestampMs = now
            runOnUiThread {
                methodChannel?.invokeMethod("onHardwareKey", "shake")
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                KeyEvent.KEYCODE_HEADSETHOOK -> {
                    methodChannel?.invokeMethod("onHardwareKey", "media_play_pause")
                    return true
                }
                KeyEvent.KEYCODE_MEDIA_NEXT -> {
                    methodChannel?.invokeMethod("onHardwareKey", "media_next")
                    return true
                }
                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                    methodChannel?.invokeMethod("onHardwareKey", "media_prev")
                    return true
                }
            }
        }

        if (interceptVolumeKeys) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> {
                    if (event.action == KeyEvent.ACTION_DOWN) {
                        methodChannel?.invokeMethod("onHardwareKey", "volume_up")
                    }
                    return true
                }
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    if (event.action == KeyEvent.ACTION_DOWN) {
                        methodChannel?.invokeMethod("onHardwareKey", "volume_down")
                    }
                    return true
                }
                KeyEvent.KEYCODE_CAMERA -> {
                    if (event.action == KeyEvent.ACTION_DOWN) {
                        methodChannel?.invokeMethod("onHardwareKey", "camera")
                    }
                    return true
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    @Suppress("DEPRECATION")
    private fun getAppUpdaterDeviceInfo(): Map<String, Any?> {
        val pkgInfo = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong())
                )
            } else {
                packageManager.getPackageInfo(packageName, PackageManager.GET_PERMISSIONS)
            }
        } catch (_: Exception) {
            null
        }

        val requestedPerms = pkgInfo?.requestedPermissions?.toSet() ?: emptySet()
        val hasInstallPermissionDeclared =
            requestedPerms.contains(Manifest.permission.REQUEST_INSTALL_PACKAGES)

        val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            hasInstallPermissionDeclared && packageManager.canRequestPackageInstalls()
        } else {
            hasInstallPermissionDeclared
        }

        val versionCodeLong = if (pkgInfo != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode
            } else {
                pkgInfo.versionCode.toLong()
            }
        } else {
            1L
        }

        return mapOf(
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
            "versionName" to (pkgInfo?.versionName ?: "1.0.0"),
            "versionCode" to versionCodeLong,
            "hasInstallPermissionDeclared" to hasInstallPermissionDeclared,
            "canRequestPackageInstalls" to canInstall,
        )
    }

    private fun openUnknownSourcesSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            )
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun installDownloadedApk(filePath: String): String {
        if (filePath.isBlank()) return "invalid_file"
        val apkFile = File(filePath)
        val updatesRoot = File(cacheDir, "apk_updates")
        val canonicalRoot = try {
            updatesRoot.canonicalPath
        } catch (_: Exception) {
            return "invalid_file"
        }
        val canonicalApk = try {
            apkFile.canonicalPath
        } catch (_: Exception) {
            return "invalid_file"
        }
        if (!apkFile.exists() ||
            !apkFile.name.lowercase().endsWith(".apk") ||
            !canonicalApk.startsWith(canonicalRoot + File.separator)
        ) {
            return "invalid_file"
        }

        val info = getAppUpdaterDeviceInfo()
        val declared = info["hasInstallPermissionDeclared"] == true
        if (!declared) {
            return "unsupported_flavor"
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            return "needs_permission"
        }

        return try {
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.apk_updater.fileprovider",
                apkFile
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            "launched"
        } catch (_: Exception) {
            "install_failed"
        }
    }
}
