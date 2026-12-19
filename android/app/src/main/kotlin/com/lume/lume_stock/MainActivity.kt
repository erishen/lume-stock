package com.lume.lume_stock

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
                    else -> result.notImplemented()
                }
            }
    }
}
