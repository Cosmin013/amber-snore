import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    excludeAppFilesFromBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  /// Recordings never leave this phone: keeps the folders the app stores
  /// nights, clips and logs in (and everything inside them) out of iCloud
  /// and computer backups.
  private func excludeAppFilesFromBackup() {
    let fileManager = FileManager.default
    let folders: [FileManager.SearchPathDirectory] = [
      .documentDirectory, .applicationSupportDirectory,
    ]
    for folder in folders {
      guard var url = fileManager.urls(for: folder, in: .userDomainMask).first else {
        continue
      }
      do {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
      } catch {
        NSLog("Could not exclude \(url.path) from backup: \(error)")
      }
    }
  }
}
