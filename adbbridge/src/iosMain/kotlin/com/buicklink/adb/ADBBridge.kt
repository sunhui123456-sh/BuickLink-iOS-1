package com.buicklink.adb

import com.flyfishxu.kadb.Kadb
import com.flyfishxu.kadb.mdns.KadbMdnsIos
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import okio.Path.Companion.toPath
import kotlin.concurrent.Volatile

/**
 * Swift-facing adapter around Kadb.
 * ADB work is invoked from a background queue by the Swift UI.
 */
class ADBBridge {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var mdns: KadbMdnsIos? = null
    private var discoveryJob: Job? = null

    @Volatile
    private var snapshot: String =
        """{"status":"stopped","pairing":[],"connections":[]}"""

    fun startDiscovery() {
        if (mdns != null) return
        val browser = KadbMdnsIos()
        mdns = browser
        browser.start()
        discoveryJob = scope.launch {
            browser.state.collect { state ->
                val pairing = state.pairDevices.joinToString(",") { endpoint ->
                    endpointJson(endpoint.name, endpoint.host, endpoint.port, "pairing")
                }
                val connections = state.connectDevices.joinToString(",") { endpoint ->
                    endpointJson(endpoint.name, endpoint.host, endpoint.port, "connection")
                }
                snapshot = "{\"status\":" + jsonString(state.status.toString()) +
                    ",\"pairing\":[" + pairing + "],\"connections\":[" + connections + "]}"
            }
        }
    }

    fun discoverySnapshot(): String = snapshot

    fun stopDiscovery() {
        discoveryJob?.cancel()
        discoveryJob = null
        mdns?.stop()
        mdns = null
        snapshot = """{"status":"stopped","pairing":[],"connections":[]}"""
    }

    /** Pair with the endpoint shown by Android Wireless debugging. */
    fun pair(host: String, port: Int, pairingCode: String): String {
        return try {
            runBlocking {
                withContext(Dispatchers.IO) {
                    Kadb.pair(host, port, pairingCode.trim())
                }
            }
            "OK: 配对成功"
        } catch (error: Throwable) {
            "ERROR: " + (error.message ?: error::class.simpleName ?: "ADB 配对失败")
        }
    }

    /** Read-only vehicle/head-unit diagnostics; no settings are changed. */
    fun readDeviceInfo(host: String, port: Int): String {
        return try {
            runBlocking {
                withContext(Dispatchers.IO) {
                    Kadb.create(host, port).use { client ->
                        client.shell(
                            "echo MODEL; getprop ro.product.model; " +
                            "echo ANDROID_RELEASE; getprop ro.build.version.release; " +
                            "echo SDK; getprop ro.build.version.sdk"
                        ).allOutput
                    }
                }
            }
        } catch (error: Throwable) {
            "ERROR: " + (error.message ?: error::class.simpleName ?: "ADB 连接失败")
        }
    }

    /** Install only the local APK explicitly selected by the user in BuickLink. */
    fun installSelectedApk(host: String, port: Int, localPath: String): String {
        return try {
            runBlocking {
                withContext(Dispatchers.IO) {
                    Kadb.create(host, port).use { client ->
                        client.install(localPath.toPath())
                    }
                }
            }
            "OK: 安装命令已完成"
        } catch (error: Throwable) {
            "ERROR: " + (error.message ?: error::class.simpleName ?: "APK 安装失败")
        }
    }

    fun close() {
        stopDiscovery()
        scope.cancel()
    }

    private fun endpointJson(name: String, host: String, port: Int, kind: String): String {
        return "{\"name\":" + jsonString(name) +
            ",\"host\":" + jsonString(host) +
            ",\"port\":" + port +
            ",\"kind\":" + jsonString(kind) + "}"
    }

    private fun jsonString(value: String): String {
        val escaped = value
            .replace("\\", "\\\\")
            .replace("\"", "\\\"")
            .replace("\n", "\\n")
            .replace("\r", "\\r")
        return "\"" + escaped + "\""
    }
}
