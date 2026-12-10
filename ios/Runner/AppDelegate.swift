import Flutter
import ImageIO
import UIKit
import Vision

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
    registerFaceFocusChannel(messenger: engineBridge.applicationRegistrar.messenger())
  }

  /// `veryfyd/face_focus`: where the face is in a picture file, so the profile
  /// photo can be cropped around it. Runs on the phone with Apple's Vision.
  private func registerFaceFocusChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "veryfyd/face_focus", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any]
      let detect: () throws -> Any?
      switch call.method {
      case "detect":
        guard let path = arguments?["path"] as? String else {
          result(FlutterError(code: "bad_args", message: "path is required", details: nil))
          return
        }
        detect = { try FaceFocusDetector.detect(atPath: path) }
      case "detectFrame":
        guard let pixels = arguments?["pixels"] as? FlutterStandardTypedData,
          let width = arguments?["width"] as? Int,
          let height = arguments?["height"] as? Int
        else {
          result(
            FlutterError(
              code: "bad_args", message: "pixels, width and height are required", details: nil))
          return
        }
        detect = {
          try FaceFocusDetector.detectFrame(pixels: pixels.data, width: width, height: height)
        }
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let answer = try detect()
          DispatchQueue.main.async { result(answer) }
        } catch {
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "detect_failed", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }
}

enum FaceFocusDetector {
  struct Unreadable: Error {}

  /// The largest face as `centerX`, `centerY` and `faceWidth` (fractions of the
  /// picture, from its top left) and `imageAspect` (width over height), or nil
  /// when there is no face. Throws when the picture cannot be read or checked.
  static func detect(atPath path: String) throws -> [String: Double]? {
    guard
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw Unreadable() }

    var orientation = CGImagePropertyOrientation.up
    if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let raw = properties[kCGImagePropertyOrientation] as? UInt32,
      let parsed = CGImagePropertyOrientation(rawValue: raw)
    {
      orientation = parsed
    }

    let request = VNDetectFaceRectanglesRequest()
    try VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
      .perform([request])

    guard
      let face = request.results?.max(by: {
        $0.boundingBox.width * $0.boundingBox.height
          < $1.boundingBox.width * $1.boundingBox.height
      })
    else { return nil }

    // The sides swap for the rotated orientations (EXIF 5 to 8).
    var width = Double(image.width)
    var height = Double(image.height)
    if orientation.rawValue >= 5 { swap(&width, &height) }
    guard width > 0, height > 0 else { throw Unreadable() }

    // Vision's origin is the bottom left; the channel's is the top left.
    let box = face.boundingBox
    return [
      "centerX": Double(box.midX),
      "centerY": 1 - Double(box.midY),
      "faceWidth": Double(box.width),
      "imageAspect": width / height,
    ]
  }

  /// Every face in an upright grayscale frame (one byte per pixel, rows packed),
  /// as `[left, top, width, height]` fractions from its top left. Throws when
  /// the frame does not match its size.
  static func detectFrame(pixels: Data, width: Int, height: Int) throws -> [[Double]] {
    guard width > 0, height > 0, pixels.count >= width * height,
      let provider = CGDataProvider(data: pixels as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8,
        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false,
        intent: .defaultIntent)
    else { throw Unreadable() }

    let request = VNDetectFaceRectanglesRequest()
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])

    // Vision's origin is the bottom left; the channel's is the top left.
    return (request.results ?? []).map { face in
      let box = face.boundingBox
      return [Double(box.minX), 1 - Double(box.maxY), Double(box.width), Double(box.height)]
    }
  }
}
