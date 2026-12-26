package com.abdoehany.routerguard.routerguard_app

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.TrafficStats
import android.net.wifi.WifiManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.Inet4Address
import java.net.InetAddress
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.abdoehany.routerguard/network"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getNetworkInfo" -> {
                        try {
                            result.success(readWifiNetworkInfo())
                        } catch (e: Exception) {
                            result.success(mapOf("isWifi" to false, "error" to e.message))
                        }
                    }

                    "getTrafficStats" -> {
                        val rx = TrafficStats.getTotalRxBytes()
                        val tx = TrafficStats.getTotalTxBytes()
                        result.success(
                            mapOf(
                                "rxBytes" to if (rx >= 0) rx else 0L,
                                "txBytes" to if (tx >= 0) tx else 0L,
                                "timestampMs" to System.currentTimeMillis()
                            )
                        )
                    }

                    "pingSweep" -> {
                        val prefix = call.argument<String>("prefix") ?: ""
                        if (prefix.isBlank() || prefix.split(".").size != 3) {
                            result.success(emptyList<Map<String, String>>())
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val devices = runNativePingSweep(prefix)
                                runOnUiThread { result.success(devices) }
                            } catch (e: Exception) {
                                runOnUiThread { result.success(emptyList<Map<String, String>>()) }
                            }
                        }.start()
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun findWifiNetwork(cm: ConnectivityManager): Network? {
        val active = cm.activeNetwork
        if (active != null) {
            val caps = cm.getNetworkCapabilities(active)
            if (caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                return active
            }
        }
        @Suppress("DEPRECATION")
        for (net in cm.allNetworks) {
            val caps = cm.getNetworkCapabilities(net)
            if (caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                return net
            }
        }
        return null
    }

    private fun readWifiNetworkInfo(): Map<String, Any?> {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val wifiNet = findWifiNetwork(cm)

        var localIp: String? = null
        var gatewayIp: String? = null
        var prefixLength = 24
        val dnsServers = mutableListOf<String>()

        if (wifiNet != null) {
            val lp = cm.getLinkProperties(wifiNet)
            if (lp != null) {
                for (la in lp.linkAddresses) {
                    val addr = la.address
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        localIp = addr.hostAddress
                        prefixLength = la.prefixLength
                        break
                    }
                }
                for (route in lp.routes) {
                    if (route.isDefaultRoute && route.gateway is Inet4Address) {
                        val gw = route.gateway?.hostAddress
                        if (!gw.isNullOrBlank() && gw != "0.0.0.0") {
                            gatewayIp = gw
                            break
                        }
                    }
                }
                for (dns in lp.dnsServers) {
                    if (dns is Inet4Address && dns.hostAddress != null) {
                        dnsServers.add(dns.hostAddress!!)
                    }
                }
            }
        }

        // Legacy DhcpInfo fallback for older ROMs or missing default route
        @Suppress("DEPRECATION")
        if (gatewayIp == null && wm.isWifiEnabled) {
            val dhcp = wm.dhcpInfo
            if (dhcp != null && dhcp.gateway != 0) {
                gatewayIp = intToIp(dhcp.gateway)
            }
            if (localIp == null && dhcp != null && dhcp.ipAddress != 0) {
                localIp = intToIp(dhcp.ipAddress)
            }
        }

        var ssid: String? = null
        var rssiDbm: Int? = null
        var linkSpeedMbps: Int? = null
        var frequencyMhz: Int? = null

        try {
            @Suppress("DEPRECATION")
            val info = wm.connectionInfo
            if (info != null) {
                val rawSsid = info.ssid?.trim('"')
                if (!rawSsid.isNullOrBlank() && rawSsid != "<unknown ssid>") {
                    ssid = rawSsid
                }
                if (info.rssi in -120..-1) rssiDbm = info.rssi
                if (info.linkSpeed > 0) linkSpeedMbps = info.linkSpeed
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP && info.frequency > 0) {
                    frequencyMhz = info.frequency
                }
            }
        } catch (_: SecurityException) {
            // SSID requires location permission on Android 10+; other metrics still work.
        }

        return mapOf(
            "isWifi" to (wifiNet != null && localIp != null),
            "localIp" to localIp,
            "gatewayIp" to gatewayIp,
            "prefixLength" to prefixLength,
            "dnsServers" to dnsServers,
            "ssid" to ssid,
            "rssiDbm" to rssiDbm,
            "linkSpeedMbps" to linkSpeedMbps,
            "frequencyMhz" to frequencyMhz
        )
    }

    private fun intToIp(i: Int): String {
        return "${i and 0xFF}.${i shr 8 and 0xFF}.${i shr 16 and 0xFF}.${i shr 24 and 0xFF}"
    }

    private fun runNativePingSweep(prefix: String): List<Map<String, String>> {
        val reachableIps = ConcurrentHashMap<String, String>()
        val pool = Executors.newFixedThreadPool(36)

        for (host in 1..254) {
            val ip = "$prefix.$host"
            pool.execute {
                var ok = false
                try {
                    val addr = InetAddress.getByName(ip)
                    if (addr.isReachable(380)) {
                        ok = true
                    }
                } catch (_: Exception) {
                }
                if (!ok) {
                    try {
                        val p = ProcessBuilder("/system/bin/ping", "-c", "1", "-W", "1", ip)
                            .redirectErrorStream(true)
                            .start()
                        val exited = p.waitFor(700, TimeUnit.MILLISECONDS)
                        if (exited && p.exitValue() == 0) {
                            ok = true
                        } else {
                            p.destroyForcibly()
                        }
                    } catch (_: Exception) {
                    }
                }
                if (ok) {
                    reachableIps[ip] = ""
                }
            }
        }
        pool.shutdown()
        pool.awaitTermination(12, TimeUnit.SECONDS)

        // Read ARP/neighbor table after sweep populates it
        val arpMap = readNeighborMacs()
        for ((ip, mac) in arpMap) {
            if (ip.startsWith("$prefix.")) {
                reachableIps[ip] = mac
            }
        }

        return reachableIps.entries
            .sortedBy { it.key.substringAfterLast(".").toIntOrNull() ?: 999 }
            .map { (ip, mac) ->
                mapOf(
                    "ip" to ip,
                    "mac" to mac.uppercase()
                )
            }
    }

    private fun readNeighborMacs(): Map<String, String> {
        val map = mutableMapOf<String, String>()
        // 1) /proc/net/arp (works on Android 9 and older, some custom ROMs)
        try {
            val file = File("/proc/net/arp")
            if (file.exists() && file.canRead()) {
                file.readLines().drop(1).forEach { line ->
                    val parts = line.trim().split(Regex("\\s+"))
                    if (parts.size >= 4) {
                        val ip = parts[0]
                        val mac = parts[3]
                        if (mac.contains(":") && mac != "00:00:00:00:00:00") {
                            map[ip] = mac
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }
        // 2) ip neigh show fallback
        try {
            val p = ProcessBuilder("/system/bin/ip", "neigh", "show")
                .redirectErrorStream(true)
                .start()
            BufferedReader(InputStreamReader(p.inputStream)).use { reader ->
                reader.lineSequence().forEach { line ->
                    val m = Regex("""(\d+\.\d+\.\d+\.\d+).*lladdr\s+([0-9a-fA-F:]{17})""")
                        .find(line)
                    if (m != null) {
                        val ip = m.groupValues[1]
                        val mac = m.groupValues[2]
                        if (mac != "00:00:00:00:00:00") {
                            map[ip] = mac
                        }
                    }
                }
            }
            p.waitFor(500, TimeUnit.MILLISECONDS)
        } catch (_: Exception) {
        }
        return map
    }
}
