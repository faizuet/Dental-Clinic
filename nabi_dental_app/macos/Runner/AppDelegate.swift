import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private let serviceChannel = "com.nabidental.nabiDentalApp/services"

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    guard let controller = flutterController() else {
      return
    }
    let channel = FlutterMethodChannel(
      name: serviceChannel,
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "ensureStarted" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.startClinicServices(result: result)
    }
  }

  private func flutterController() -> FlutterViewController? {
    for window in NSApp.windows {
      if let controller = window.contentViewController as? FlutterViewController {
        return controller
      }
    }
    return nil
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    stopClinicServices()
    return .terminateNow
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  private func serviceScript() -> String? {
    if let bundled = Bundle.main.path(forResource: "nabi-service", ofType: "sh") {
      return bundled
    }
    return nil
  }

  private func startClinicServices(result: @escaping FlutterResult) {
    guard let script = serviceScript() else {
      result("skipped")
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let outcome = self.runService(script: script, command: "start")
      DispatchQueue.main.async {
        result(outcome)
      }
    }
  }

  private func stopClinicServices() {
    guard let script = serviceScript() else {
      return
    }
    _ = runService(script: script, command: "stop")
  }

  private func runService(script: String, command: String) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script, command]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      return "Nabi Dental Clinic could not start. Wait a moment and open it again."
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    let text = String(data: data, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if process.terminationStatus == 0 {
      return "ready"
    }
    let lastLine = text.components(separatedBy: .newlines).last ?? ""
    if lastLine.isEmpty {
      return "Nabi Dental Clinic could not start. Wait a moment and open it again."
    }
    return lastLine
  }
}
