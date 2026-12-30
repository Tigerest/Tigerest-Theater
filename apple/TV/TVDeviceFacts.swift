import AVFoundation
import UIKit
import VideoToolbox

/// What this Apple TV can do, for the log a viewer reads or sends: never the name the viewer gave it, a number of its
/// own or an address.
@MainActor enum TVDeviceFacts {
    /// AppleTV14,1
    static let model: String = {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return "Apple TV（模拟器，\(simulated)）" }
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        guard size > 0 else { return "Apple TV" }
        var name = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &name, &size, nil, 0)
        return String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }()
    static var screen: String { let mode = UIScreen.main.nativeBounds.size; return "\(Int(mode.width))x\(Int(mode.height)) \(UIScreen.main.maximumFramesPerSecond) Hz" }

    private static let formats: [(String, CMVideoCodecType)] = [("H.264", kCMVideoCodecType_H264), ("HEVC", kCMVideoCodecType_HEVC), ("VP9", kCMVideoCodecType_VP9), ("AV1", kCMVideoCodecType_AV1), ("杜比视界", kCMVideoCodecType_DolbyVisionHEVC)]
    /// A route's kind; the name it goes by may be a person's.
    private static let outputs: [AVAudioSession.Port: String] = [.HDMI: "HDMI", .airPlay: "隔空播放", .bluetoothA2DP: "蓝牙", .bluetoothLE: "蓝牙", .headphones: "耳机", .builtInSpeaker: "内置扬声器", .usbAudio: "USB"]

    /// One fact a line.
    static func lines(version: String) -> [String] {
        let process = ProcessInfo.processInfo, session = AVAudioSession.sharedInstance()
        let sound = session.currentRoute.outputs.map { (outputs[$0.portType] ?? $0.portType.rawValue) + "，\($0.channels?.count ?? 0) 声道" + ($0.isSpatialAudioEnabled ? "，空间音频" : "") }
        return ["版本：\(version)", "设备：\(model)，tvOS \(UIDevice.current.systemVersion)", "芯片：\(process.activeProcessorCount) 核；内存 \(process.physicalMemory >> 20) MB",
                "画面：\(screen)，HDR：\(AVPlayer.eligibleForHDRPlayback ? "支持" : "不支持")", "声音：\(sound.isEmpty ? "没有找到输出" : sound.joined(separator: "；"))，最多 \(session.maximumOutputNumberOfChannels) 声道"]
            + formats.map { "解码 \($0.0)：" + (VTIsHardwareDecodeSupported($0.1) ? "硬件" : "没有硬件解码器") }
    }
}
