import CFFShim
import FernsyCore
import Foundation
import VideoToolbox

/// Whether this device plays a Jellyfin item's original file itself: shared by streaming (direct
/// play or transcode) and the download menu, which offers the smaller versions first when it
/// cannot (jellyfin-offline-downloads design C).
public enum JellyfinPlayability {
    /// Why Fernsy cannot play the original itself (a short reason for the log and the player's
    /// info), or nil when it can.
    public static func transcodeReason(_ source: JFMediaSource) -> String? {
        guard let video = (source.mediaStreams ?? []).first(where: { $0.type == "Video" }) else { return nil }
        // Profile 5 has no HDR10/SDR base layer: without a Dolby Vision decoder the colours are wrong.
        if video.videoRangeType == "DOVI" && !DVDecoder.isAvailable { return "Dolby Vision Profil 5" }
        let codec = (video.codec ?? "").lowercased()
        if codec == "av1" && !VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) { return "AV1 ohne Hardware-Decoder" }
        if !codec.isEmpty && avcodec_find_decoder_by_name(codec) == nil { return "Codec \(codec)" }
        return nil
    }

    /// The device plays the original file without the server.
    public static func playsOriginal(_ source: JFMediaSource) -> Bool { transcodeReason(source) == nil }
}
