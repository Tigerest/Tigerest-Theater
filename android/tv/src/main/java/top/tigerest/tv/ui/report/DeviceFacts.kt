package top.tigerest.tv.ui.report

import android.app.ActivityManager
import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import android.view.Display
import org.json.JSONObject
import top.tigerest.theater.BuildConfig
import top.tigerest.theater.DiagnosticsLog
import top.tigerest.tv.core.words

/** What this box can do, for the log a viewer reads or sends: never a name the viewer gave it, a serial number or an address. */
object DeviceFacts {
    private val FORMATS = listOf("H.264" to "video/avc", "HEVC" to "video/hevc", "VP9" to "video/x-vnd.on2.vp9", "AV1" to "video/av01", "杜比视界" to "video/dolby-vision")
    /** What Android decodes on the processor itself is not hardware. */
    private val SOFTWARE = listOf("OMX.google.", "c2.android.", "c2.google.")
    private val HDR = mapOf(1 to "杜比视界", 2 to "HDR10", 3 to "HLG", 4 to "HDR10+")
    private val SOUND = mapOf(AudioFormat.ENCODING_AC3 to "AC3", AudioFormat.ENCODING_E_AC3 to "E-AC3", AudioFormat.ENCODING_E_AC3_JOC to "E-AC3 全景声", AudioFormat.ENCODING_DTS to "DTS", AudioFormat.ENCODING_DTS_HD to "DTS-HD", AudioFormat.ENCODING_DOLBY_TRUEHD to "TrueHD")
    private val OUTPUTS = mapOf(AudioDeviceInfo.TYPE_HDMI to "HDMI", AudioDeviceInfo.TYPE_HDMI_ARC to "HDMI ARC", 29 to "HDMI eARC", AudioDeviceInfo.TYPE_LINE_DIGITAL to "数字输出", AudioDeviceInfo.TYPE_LINE_ANALOG to "模拟输出", AudioDeviceInfo.TYPE_BUILTIN_SPEAKER to "内置扬声器", AudioDeviceInfo.TYPE_BLUETOOTH_A2DP to "蓝牙", AudioDeviceInfo.TYPE_USB_DEVICE to "USB")

    /** One fact a line. Asking for the decoders takes a slow box a moment: not on the main thread. */
    fun lines(context: Context): List<String> {
        val memory = ActivityManager.MemoryInfo().also { context.getSystemService(ActivityManager::class.java).getMemoryInfo(it) }
        val display = context.getSystemService(android.hardware.display.DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)
        @Suppress("DEPRECATION") // The mode's own HDR types are Android 14's.
        val hdr = display?.hdrCapabilities?.supportedHdrTypes?.joinToString("、") { HDR[it] ?: "$it" }.orEmpty().ifEmpty { "不支持" }
        val chip = if (Build.VERSION.SDK_INT >= 31) "${Build.SOC_MANUFACTURER} ${Build.SOC_MODEL}" else Build.HARDWARE
        return listOf(
            "版本：${BuildConfig.VERSION_NAME} ${BuildConfig.GIT_REVISION}",
            "设备：${Build.MANUFACTURER} ${Build.MODEL}，Android ${Build.VERSION.RELEASE}（API ${Build.VERSION.SDK_INT}），${Build.SUPPORTED_ABIS.joinToString()}",
            "芯片：$chip，${Runtime.getRuntime().availableProcessors()} 核；内存 ${memory.totalMem shr 20} MB，可用 ${memory.availMem shr 20} MB${if (memory.lowMemory) "，内存不足" else ""}",
            "画面：${display?.mode?.run { "$physicalWidth×$physicalHeight，${"%.2f".format(refreshRate)} Hz" }}，HDR：$hdr",
            "声音：" + sound(context).ifEmpty { "没有找到输出" },
        ) + decoders()
    }
    private fun sound(context: Context) = context.getSystemService(AudioManager::class.java).getDevices(AudioManager.GET_DEVICES_OUTPUTS).mapNotNull { device ->
        val name = OUTPUTS[device.type] ?: return@mapNotNull null
        val channels = device.channelCounts.maxOrNull()?.takeIf { it > 0 }?.let { "最多 $it 声道" }
        listOfNotNull(name, channels, device.encodings.toList().mapNotNull(SOUND::get).distinct().takeIf { it.isNotEmpty() }?.joinToString("、", "接受 ")).joinToString(" ")
    }.distinct().joinToString("；")
    private fun decoders(): List<String> {
        // The same decoder under two names is one.
        val all = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { info -> !info.isEncoder && SOFTWARE.none(info.name::startsWith) }
        return FORMATS.map { (name, type) ->
            val found = all.filter { codec -> codec.supportedTypes.any { it.equals(type, true) } }
            "解码 $name：" + if (found.isEmpty()) "没有硬件解码器" else found.map { it.name }.distinct().joinToString() + found.firstNotNullOfOrNull { size(it, type) }.orEmpty()
        }
    }
    private fun size(codec: MediaCodecInfo, type: String): String? = runCatching {
        codec.getCapabilitiesForType(type).videoCapabilities?.run {
            "，最大 ${supportedWidths.upper}×${supportedHeights.upper}" + if (isSizeSupported(3840, 2160)) "，4K 最多每秒 ${getSupportedFrameRatesFor(3840, 2160).upper.toInt()} 帧" else "，没有 4K"
        }
    }.getOrNull()

    /** The log as it stands, with these facts at its end: null when there is none. */
    fun snapshot(context: Context): JSONObject? {
        for (line in lines(context)) DiagnosticsLog.app.record("info", "Device: $line")
        return DiagnosticsLog.app.collect().takeIf { it.words("logText") != null }
    }
}
