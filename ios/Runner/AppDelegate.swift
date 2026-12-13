import Flutter
import UIKit
import VisionKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "OffynexDocumentScannerPlugin")
    OffynexDocumentScannerPlugin.register(with: registrar)
  }
}

private final class OffynexDocumentScannerPlugin: NSObject, FlutterPlugin, VNDocumentCameraViewControllerDelegate {
  private var pendingResult: FlutterResult?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.offynexbd/document_scanner",
      binaryMessenger: registrar.messenger()
    )
    let instance = OffynexDocumentScannerPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "captureDocument" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard VNDocumentCameraViewController.isSupported else {
      result(FlutterError(
        code: "SCANNER_UNAVAILABLE",
        message: "Document camera scanning is not supported on this device.",
        details: nil
      ))
      return
    }
    guard pendingResult == nil else {
      result(FlutterError(code: "SCANNER_BUSY", message: "A scan is already active.", details: nil))
      return
    }
    DispatchQueue.main.async {
      guard let presenter = Self.topViewController() else {
        result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "Unable to present document scanner.", details: nil))
        return
      }
      let scanner = VNDocumentCameraViewController()
      scanner.delegate = self
      self.pendingResult = result
      presenter.present(scanner, animated: true)
    }
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard let root = scenes
      .flatMap({ $0.windows })
      .first(where: { $0.isKeyWindow })?
      .rootViewController else { return nil }
    var top = root
    while let presented = top.presentedViewController {
      top = presented
    }
    return top
  }

  func documentCameraViewController(
    _ controller: VNDocumentCameraViewController,
    didFinishWith scan: VNDocumentCameraScan
  ) {
    controller.dismiss(animated: true) {
      let callback = self.pendingResult
      self.pendingResult = nil

      guard scan.pageCount > 0 else {
        callback?(FlutterError(code: "EMPTY_SCAN", message: "No pages were captured.", details: nil))
        return
      }
      guard scan.pageCount <= 50 else {
        callback?(FlutterError(code: "PAGE_LIMIT", message: "A scan can contain at most 50 pages.", details: nil))
        return
      }

      let pageRect = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
      var pageImages: [FlutterStandardTypedData] = []
      var totalImageBytes = 0
      let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
      let pdfData = renderer.pdfData { context in
        for index in 0..<scan.pageCount {
          let image = scan.imageOfPage(at: index)
          guard let jpeg = image.jpegData(compressionQuality: 0.88),
                !jpeg.isEmpty,
                jpeg.count <= 30 * 1024 * 1024 else {
            continue
          }
          totalImageBytes += jpeg.count
          guard totalImageBytes <= 50 * 1024 * 1024 else {
            continue
          }
          pageImages.append(FlutterStandardTypedData(bytes: jpeg))
          context.beginPage()
          let imageSize = image.size
          guard imageSize.width > 0, imageSize.height > 0 else { continue }
          let scale = min(pageRect.width / imageSize.width, pageRect.height / imageSize.height)
          let drawSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
          let drawRect = CGRect(
            x: (pageRect.width - drawSize.width) / 2,
            y: (pageRect.height - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
          )
          image.draw(in: drawRect)
        }
      }

      guard pageImages.count == scan.pageCount else {
        callback?(FlutterError(
          code: "PAGE_IMAGE_LIMIT",
          message: "A page image is invalid or the scan exceeds the 50 MB image limit.",
          details: nil
        ))
        return
      }
      guard !pdfData.isEmpty, pdfData.count <= 50 * 1024 * 1024 else {
        callback?(FlutterError(
          code: "PDF_SIZE_LIMIT",
          message: "The generated scan PDF is empty or exceeds 50 MB.",
          details: nil
        ))
        return
      }
      callback?([
        "pdf": FlutterStandardTypedData(bytes: pdfData),
        "images": pageImages
      ])
    }
  }

  func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
    controller.dismiss(animated: true) {
      let callback = self.pendingResult
      self.pendingResult = nil
      callback?(nil)
    }
  }

  func documentCameraViewController(
    _ controller: VNDocumentCameraViewController,
    didFailWithError error: Error
  ) {
    controller.dismiss(animated: true) {
      let callback = self.pendingResult
      self.pendingResult = nil
      callback?(FlutterError(code: "SCAN_FAILED", message: error.localizedDescription, details: nil))
    }
  }
}
