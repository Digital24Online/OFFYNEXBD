import Flutter
import UIKit
import VisionKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var documentScanner: DocumentScannerCoordinator?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "com.offynexbd.offynexbd/document_scanner",
      binaryMessenger: engineBridge.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "scanDocument" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard VNDocumentCameraViewController.isSupported else {
        result(FlutterError(
          code: "SCANNER_UNAVAILABLE",
          message: "The native document scanner is not supported on this device.",
          details: nil
        ))
        return
      }
      guard let presenter = self?.topViewController() else {
        result(FlutterError(
          code: "PRESENTER_UNAVAILABLE",
          message: "Could not open the document scanner.",
          details: nil
        ))
        return
      }
      let coordinator = DocumentScannerCoordinator(result: result) { [weak self] in
        self?.documentScanner = nil
      }
      self?.documentScanner = coordinator
      coordinator.present(from: presenter)
    }
  }

  private func topViewController(
    from root: UIViewController? = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first(where: { $0.isKeyWindow })?.rootViewController
  ) -> UIViewController? {
    if let navigation = root as? UINavigationController {
      return topViewController(from: navigation.visibleViewController)
    }
    if let tab = root as? UITabBarController {
      return topViewController(from: tab.selectedViewController)
    }
    if let presented = root?.presentedViewController {
      return topViewController(from: presented)
    }
    return root
  }
}

private final class DocumentScannerCoordinator: NSObject, VNDocumentCameraViewControllerDelegate {
  private var result: FlutterResult?
  private weak var presenter: UIViewController?
  private let onFinish: () -> Void

  init(result: @escaping FlutterResult, onFinish: @escaping () -> Void) {
    self.result = result
    self.onFinish = onFinish
  }

  func present(from presenter: UIViewController) {
    self.presenter = presenter
    let scanner = VNDocumentCameraViewController()
    scanner.delegate = self
    presenter.present(scanner, animated: true)
  }

  func documentCameraViewController(
    _ controller: VNDocumentCameraViewController,
    didFinishWith scan: VNDocumentCameraScan
  ) {
    var outputDirectory: URL?
    do {
      guard scan.pageCount > 0, scan.pageCount <= 50 else {
        throw NSError(
          domain: "OFFYNEXBD.DocumentScanner",
          code: 1,
          userInfo: [NSLocalizedDescriptionKey: "A scan must contain between 1 and 50 pages."]
        )
      }
      let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("OFFYNEXBD-Scan-\(UUID().uuidString)", isDirectory: true)
      outputDirectory = directory
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
      )
      var paths: [String] = []
      for index in 0..<scan.pageCount {
        let url = directory.appendingPathComponent("page-\(index + 1).jpg")
        guard let data = scan.imageOfPage(at: index).jpegData(compressionQuality: 0.92) else {
          throw NSError(
            domain: "OFFYNEXBD.DocumentScanner",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Could not encode scanned page \(index + 1)."]
          )
        }
        try data.write(to: url, options: .atomic)
        paths.append(url.path)
      }
      controller.dismiss(animated: true) { [weak self] in
        self?.finish(paths)
      }
    } catch {
      if let directory = outputDirectory {
        try? FileManager.default.removeItem(at: directory)
      }
      controller.dismiss(animated: true) { [weak self] in
        self?.finish(FlutterError(
          code: "SCAN_SAVE_FAILED",
          message: error.localizedDescription,
          details: nil
        ))
      }
    }
  }

  func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
    controller.dismiss(animated: true) { [weak self] in
      self?.finish(nil)
    }
  }

  func documentCameraViewController(
    _ controller: VNDocumentCameraViewController,
    didFailWithError error: Error
  ) {
    controller.dismiss(animated: true) { [weak self] in
      self?.finish(FlutterError(
        code: "SCAN_CAPTURE_FAILED",
        message: error.localizedDescription,
        details: nil
      ))
    }
  }

  private func finish(_ value: Any?) {
    let callback = result
    result = nil
    callback?(value)
    onFinish()
  }
}
