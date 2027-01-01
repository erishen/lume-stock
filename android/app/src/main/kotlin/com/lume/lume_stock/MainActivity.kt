package com.lume.lume_stock

import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    // Dart 侧 LumeEngine 通过这个通道拿 nativeLibraryDir，
    // 用于定位随包分发的 lume-core 可执行文件（jniLibs/<abi>/liblume.so）。
    // targetSdk 29+ 禁止从应用数据目录 exec，nativeLibraryDir 是唯一可执行位置。
    private val lumeChannel = "flutter_app/lume"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, lumeChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "nativeLibDir" -> result.success(applicationInfo.nativeLibraryDir)
                    "signingCertSha256" -> result.success(signingCertSha256())
                    else -> result.notImplemented()
                }
            }
    }

    // APK 签名证书 SHA-256（64 位小写 hex）。Dart 侧与 pin 比对，
    // 不一致即拒绝运行（检测重打包 APK）；pin 未配置时 Dart 侧跳过该检查。
    private fun signingCertSha256(): String? {
        return try {
            val pm = packageManager
            val certBytes: ByteArray? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = pm.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                val si = info.signingInfo
                val sigs = if (si != null) {
                    if (si.hasMultipleSigners()) si.apkContentsSigners else si.signingCertificateHistory
                } else null
                sigs?.firstOrNull()?.toByteArray()
            } else {
                @Suppress("DEPRECATION")
                val info = pm.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
                @Suppress("DEPRECATION")
                info.signatures?.firstOrNull()?.toByteArray()
            }
            if (certBytes == null) return null
            MessageDigest.getInstance("SHA-256")
                .digest(certBytes)
                .joinToString("") { "%02x".format(it) }
        } catch (e: Exception) {
            null
        }
    }
}
