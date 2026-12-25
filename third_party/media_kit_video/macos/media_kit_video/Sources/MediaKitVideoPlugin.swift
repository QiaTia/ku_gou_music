import FlutterMacOS
import Foundation

/// video_player_media_kit is only enabled on Windows; on macOS the plugin is
/// registered by Flutter but never initialized, so a no-op stub is sufficient.
public final class MediaKitVideoPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {}
}
