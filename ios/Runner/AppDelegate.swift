import Flutter
import Network
import UIKit
import UserNotifications
import WidgetKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets a notification tapped while the app is running reach Dart.
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }
    // The widgets' and notifications' read with the app off the screen
    // (`outside_background.dart`): a BGAppRefreshTask, which iOS runs when it
    // decides to, no sooner than fifteen minutes after the last. Registered
    // here because iOS takes a task's handler only before launch finishes; the
    // engine it runs in gets the app's plugins, so the read reaches the
    // servers, the keychain and the disk the way the app does.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
      // The run writes where the widgets read, in this engine as in the app's.
      if let registrar = registry.registrar(forPlugin: "OutsideChannel") {
        OutsideChannel.register(with: registrar.messenger())
      }
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "com.matthwlabs.cupola.outside",
      earliestBeginInSeconds: NSNumber(value: 15 * 60)
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    SecureClipboardChannel.register(with: messenger)
    LocalNetworkAccessChannel.register(with: messenger)
    OutsideChannel.register(with: messenger)
    TestlabIdentityChannel.register(with: messenger)
    AppearanceChannel.register(with: messenger)
    OpenedFilesChannel.register(with: messenger)
  }
}

/// Reads the `.torrent` or `.nzb` the system opened Cupola with: `read` on
/// `cupola/opened` (`lib/features/opened/data/opened_items.dart`), which
/// Android answers in `MainActivity`.
///
/// Files opens the person's own file and not a copy, and iOS lets us read it
/// only through the very `URL` it handed over. Dart is given its text, as a
/// route, so the `URL` waits here until Dart asks for it.
enum OpenedFilesChannel {
  /// One file iOS opened Cupola with. `isCopy` is iOS's word for one it made
  /// for us (a share sheet may still send those), and only that is ours to
  /// delete.
  struct Opened {
    let url: URL
    let isCopy: Bool
  }

  private struct TooLarge: Error {}

  /// Read and written on the main thread alone.
  private static var waiting: [Opened] = []

  /// Keeps the files among `contexts` for when Dart asks. Called before Flutter
  /// passes the addresses on.
  static func hold(_ contexts: Set<UIOpenURLContext>) {
    for context in contexts where context.url.isFileURL {
      waiting.append(
        Opened(url: context.url, isCopy: !context.options.openInPlace))
    }
  }

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "cupola/opened",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "read" else {
        result(FlutterMethodNotImplemented)
        return
      }
      // By path: Dart writes the same address with its own percent-encoding.
      guard let arguments = call.arguments as? [String: Any],
        let limit = arguments["limit"] as? Int,
        let path = (arguments["uri"] as? String).flatMap({ URL(string: $0) })?.path,
        let index = waiting.firstIndex(where: { $0.url.path == path })
      else {
        result(refusal("unreadable"))
        return
      }
      let opened = waiting.remove(at: index)
      // Off the main thread: a file kept in iCloud is downloaded as it is read.
      DispatchQueue.global(qos: .userInitiated).async {
        let answer = Result { try read(opened, limit: limit) }
        DispatchQueue.main.async {
          switch answer {
          case .success(let bytes):
            result([
              "name": opened.url.lastPathComponent,
              "bytes": FlutterStandardTypedData(bytes: bytes),
            ])
          case .failure(let error):
            // The message may hold the file's address: only the reason goes
            // back.
            result(refusal(error is TooLarge ? "too_large" : "unreadable"))
          }
        }
      }
    }
  }

  /// The bytes of `opened`. A copy made for us is deleted whatever comes of it,
  /// since nothing else ever empties the folder iOS puts them in. The person's
  /// own file is read and left alone.
  static func read(_ opened: Opened, limit: Int) throws -> Data {
    let url = opened.url
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if opened.isCopy { try? FileManager.default.removeItem(at: url) }
      if scoped { url.stopAccessingSecurityScopedResource() }
    }
    var refused: NSError?
    var answer: Result<Data, Error>?
    NSFileCoordinator().coordinate(
      readingItemAt: url, options: .withoutChanges, error: &refused
    ) { readable in
      answer = Result {
        let size = try readable.resourceValues(forKeys: [.fileSizeKey]).fileSize
        if let size, size > limit { throw TooLarge() }
        return try Data(contentsOf: readable)
      }
    }
    if let refused { throw refused }
    guard let answer else { throw CocoaError(.fileReadUnknown) }
    return try answer.get()
  }

  private static func refusal(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }
}

/// The app's theme, as the platform shows it: `setTheme` on `cupola/appearance`
/// (`lib/core/appearance_channel.dart`) sets each window's style, and
/// `applyStored` applies the saved choice before Flutter draws its first frame.
enum AppearanceChannel {
  /// Where the `shared_preferences` plugin keeps the app's `theme_mode` on iOS:
  /// `SharedPreferences.getInstance()` uses the legacy API, which writes
  /// `UserDefaults.standard` (no suite) and prefixes every key with `flutter.`.
  static let storedThemeKey = "flutter.theme_mode"

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "cupola/appearance",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "setTheme":
        guard let name = call.arguments as? String, let style = style(for: name) else {
          result(FlutterError(code: "unknown_theme", message: "Not a theme name", details: nil))
          return
        }
        apply(style)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// `system` hands the choice back to the system (`.unspecified`). An absent or
  /// unknown name is `system` too, since that is the app's default.
  static func style(for name: String) -> UIUserInterfaceStyle? {
    switch name {
    case "light": return .light
    case "dark": return .dark
    case "system": return .unspecified
    default: return nil
    }
  }

  static func apply(_ style: UIUserInterfaceStyle) {
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      for window in windowScene.windows {
        window.overrideUserInterfaceStyle = style
      }
    }
  }

  /// Applies the stored choice to `window` before anything is drawn in it.
  static func applyStored(to window: UIWindow?) {
    let name = UserDefaults.standard.string(forKey: storedThemeKey)
    let style = name.flatMap { style(for: $0) } ?? .unspecified
    window?.overrideUserInterfaceStyle = style
  }
}

/// The identity a seeded build can prove from inside its own process.
///
/// `Platform.environment` carries no `HOME` on iOS, and the data container's
/// path is a UUID rather than the bundle id, so neither can prove which app is
/// running. `Bundle.main` and `NSHomeDirectory()` are the process's actual
/// identity and destination, not a guess from an environment variable. The
/// lab's seed refuses to write unless they name the testlab build and its own
/// App Group.
enum TestlabIdentityChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "cupola/testlab",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "identity" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let group =
        (Bundle.main.object(forInfoDictionaryKey: "CupolaAppGroup") as? String)
        ?? ""
      let folder = FileManager.default
        .containerURL(forSecurityApplicationGroupIdentifier: group)?
        .path
      result([
        "bundle": Bundle.main.bundleIdentifier ?? "",
        "home": NSHomeDirectory(),
        "group": group,
        "groupFolder": folder ?? "",
        "preferences":
          NSHomeDirectory() + "/Library/Preferences/"
          + (Bundle.main.bundleIdentifier ?? "") + ".plist",
      ])
    }
  }
}

/// What Cupola shows outside itself (`outside_native.dart`): the folder the
/// widgets read, which only the App Group can name, and the widgets. Android
/// answers the same three methods in `packages/outside_channel`, a plugin
/// because the background read runs in an engine of WorkManager's own.
enum OutsideChannel {
  /// The group the extension reads (`outsideGroup` in
  /// `CupolaWidgets/OutsideShelf.swift`) and both entitlements carry: change
  /// one and the others with it, or the widgets read a folder the app never
  /// writes. The build setting lets an isolated build (testlab, dev) carry an
  /// App Group of its own, so it never reads or writes the house's widgets.
  static let group =
    (Bundle.main.object(forInfoDictionaryKey: "CupolaAppGroup") as? String)
    ?? "group.com.matthwlabs.cupola"

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "cupola/outside", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "sharedFolder":
        // Nil when the build carries no App Group: Dart keeps the file in
        // the app's own folder, and no widget reads it.
        let folder = FileManager.default
          .containerURL(forSecurityApplicationGroupIdentifier: group)?
          .appendingPathComponent("outside", isDirectory: true)
        result(folder?.path)
      case "reload":
        WidgetCenter.shared.reloadAllTimelines()
        result(nil)
      case "installed":
        WidgetCenter.shared.getCurrentConfigurations { answer in
          let any = (try? answer.get())?.isEmpty == false
          DispatchQueue.main.async { result(any) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Copies a credential without letting it reach the user's other devices.
///
/// The general pasteboard syncs through Universal Clipboard, so a plain copy of
/// an API key hands it to every other device signed into the same account.
/// `localOnly` is what keeps it on this one and `expirationDate` is what stops
/// it lingering there; neither is reachable from Flutter's clipboard plumbing:
/// hence this channel. Dart falls back to a plain copy whenever `copySecret`
/// answers false, so nothing here can break the copy button.
enum SecureClipboardChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.matthwlabs.cupola/secure_clipboard",
      binaryMessenger: messenger
    )

    channel.setMethodCallHandler { call, result in
      guard call.method == "copySecret" else {
        result(FlutterMethodNotImplemented)
        return
      }

      let arguments = call.arguments as? [String: Any]
      guard let secret = arguments?["secret"] as? String, !secret.isEmpty else {
        result(false)
        return
      }

      let seconds = arguments?["expiresInSeconds"] as? Int ?? 0
      result(copySecret(secret, expiresIn: seconds))
    }
  }

  private static func copySecret(_ secret: String, expiresIn seconds: Int) -> Bool {
    // Spelled out rather than taken from UniformTypeIdentifiers: the string is
    // the pasteboard's own identifier and importing a framework for it would be
    // the only new dependency in this file.
    let plainText = "public.utf8-plain-text"
    var options: [UIPasteboard.OptionsKey: Any] = [.localOnly: true]
    if seconds > 0 {
      // UIKit expires the item itself, so the key is gone even if the app never
      // gets to run its own timed clear. That clear stays as well: it is the
      // only half of this that works on every OS.
      options[.expirationDate] = Date().addingTimeInterval(TimeInterval(seconds))
    }

    UIPasteboard.general.setItems([[plainText: secret]], options: options)
    return true
  }
}

/// Answers whether iOS is letting Cupola onto the local network, and takes the
/// user to the toggle when it is not.
///
/// Every service Cupola exists to manage lives on the user's own network, and
/// since iOS 14 the first connection to one raises a permission alert. The
/// connection that raised it fails, silently, as "no route to host", so
/// without this channel a first-run test reports an unreachable server while the
/// alert asking to make it reachable is still on screen. Dart calls `resolve`
/// only *after* such a failure, which is what makes it safe: the alert is
/// already up, and this waits for the answer rather than adding a second prompt.
///
/// There is no API that reads this permission. Apple's own answer, and the one
/// implemented here, is to advertise a throwaway Bonjour service, browse for it,
/// and watch what the browser says: finding it proves access, and
/// `kDNSServiceErr_PolicyDenied` proves refusal.
enum LocalNetworkAccessChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.matthwlabs.cupola/local_network",
      binaryMessenger: messenger
    )

    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "resolve":
        let arguments = call.arguments as? [String: Any]
        let milliseconds = arguments?["timeoutMs"] as? Int ?? 20000
        resolve(timeout: TimeInterval(milliseconds) / 1000, result: result)
      case "openSettings":
        // Lands on Cupola's own page, which is where the Local Network toggle
        // is: deep-linking any further into Settings is not something iOS
        // offers, and the sentence beside the button names the rest of the path.
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
          result(false)
          return
        }
        UIApplication.shared.open(url, options: [:]) { result($0) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// The probe in flight, and everyone waiting on it.
  ///
  /// One probe answers every waiter, which is what keeps the ten services
  /// onboarding tests in parallel from each standing up their own Bonjour
  /// listener to learn the same fact. Coalescing lives here rather than in Dart
  /// because this side can also *cancel*; a shared future on the Dart side is a
  /// promise nothing completes once the caller that owned it is gone. A waiter
  /// that arrives late inherits the running probe's deadline rather than
  /// extending it; the verdict is the same either way.
  ///
  /// `AnyObject` so this property does not inherit the probe's own availability.
  private static var live: AnyObject?
  private static var waiting: [FlutterResult] = []

  private static func resolve(timeout: TimeInterval, result: @escaping FlutterResult) {
    // Before iOS 14 there is no permission to be blocked by, so there is
    // nothing here that could explain a failure.
    guard #available(iOS 14.0, *) else {
      result("unrestricted")
      return
    }

    waiting.append(result)
    // Already asking. The running probe answers this caller too.
    if live != nil { return }

    let probe = LocalNetworkProbe()
    live = probe
    probe.run(timeout: timeout) { verdict in
      // Back on the platform thread, both because `FlutterResult` expects it and
      // because `live` and `waiting` are only ever touched there.
      DispatchQueue.main.async {
        live = nil
        let pending = waiting
        waiting = []
        for answer in pending { answer(verdict) }
      }
    }
  }
}

/// One local-network verdict, from a Bonjour service that exists for no other
/// purpose.
@available(iOS 14.0, *)
private final class LocalNetworkProbe {
  /// Matches `NSBonjourServices` in Info.plist. Bonjour caps the name at 15
  /// characters, which is why it is not spelled `_cupola-lan-check`.
  private static let serviceType = "_cupola-check._tcp"

  /// `kDNSServiceErr_PolicyDenied`, spelled out rather than imported: the
  /// constant lives in `dnssd`, and Network only guarantees the error *case*.
  private static let policyDenied: Int32 = -65570

  /// A grant that lands later than this was answered by a person, so the
  /// connection that failed a moment ago was dialled through a gate that has
  /// since opened and deserves a retry.
  ///
  /// Measured rather than guessed: a cold Bonjour registration and discovery on an
  /// already-granted machine took 0.97s, so the obvious ~1s threshold sits right
  /// on top of it. The asymmetry decides the rest: reading a fast human as
  /// `granted` costs them one tap on Test, while reading a slow round trip as
  /// `just_granted` re-runs a doomed connection in full.
  private static let humanDelay: TimeInterval = 2.5

  private let queue = DispatchQueue(label: "com.matthwlabs.cupola.local-network")
  private let name = UUID().uuidString
  private var listener: NWListener?
  private var browser: NWBrowser?
  private var settled = false
  private var startedAt = Date()
  private var completion: ((String) -> Void)?

  func run(timeout: TimeInterval, completion: @escaping (String) -> Void) {
    queue.async { self.start(timeout: timeout, completion: completion) }
  }

  private func start(timeout: TimeInterval, completion: @escaping (String) -> Void) {
    self.completion = completion
    startedAt = Date()

    // The listener is what gives the browser something to find, and finding it
    // is the only positive proof of access. A listener that cannot start is
    // deliberately *not* fatal to the probe: the browser alone still reports a
    // refusal, and reporting "unknown" early would throw that away.
    do {
      let listener = try NWListener(using: .tcp)
      listener.service = NWListener.Service(name: name, type: Self.serviceType)
      // Required: a listener with no handler for incoming connections fails
      // instead of starting. Nothing ever connects to this one.
      listener.newConnectionHandler = { $0.cancel() }
      listener.start(queue: queue)
      self.listener = listener
    } catch {
      self.listener = nil
    }

    let parameters = NWParameters()
    parameters.includePeerToPeer = true
    let browser = NWBrowser(
      for: .bonjour(type: Self.serviceType, domain: nil),
      using: parameters
    )
    browser.stateUpdateHandler = { [weak self] state in
      switch state {
      case .waiting(let error), .failed(let error):
        if Self.isPolicyDenied(error) { self?.settle("denied") }
      default:
        break
      }
    }
    browser.browseResultsChangedHandler = { [weak self] results, _ in
      guard let self else { return }
      let found = results.contains { candidate in
        if case let .service(name, _, _, _) = candidate.endpoint {
          return name == self.name
        }
        return false
      }
      guard found else { return }
      let waited = Date().timeIntervalSince(self.startedAt)
      self.settle(waited > Self.humanDelay ? "just_granted" : "granted")
    }
    browser.start(queue: queue)
    self.browser = browser

    // The alert can sit unanswered forever; the user may have put the phone
    // down. `unknown` claims nothing, so Dart reports the connection failure it
    // already had.
    queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
      self?.settle("unknown")
    }
  }

  /// Always on `queue`, which is what makes the once-only guard sound.
  private func settle(_ verdict: String) {
    guard !settled else { return }
    settled = true
    listener?.cancel()
    listener = nil
    browser?.cancel()
    browser = nil
    let finish = completion
    completion = nil
    finish?(verdict)
  }

  /// Only the mDNS refusal counts, and deliberately not a POSIX `EACCES`/`EPERM`
  /// alongside it: a sandbox that may browse but not advertise fails the same way,
  /// and reading that as a refusal would tell a user whose permission is switched
  /// on to go and switch it on. Missing a refusal costs the old behaviour; the
  /// plain connection failure, while inventing one sends the user somewhere there
  /// is nothing to fix.
  private static func isPolicyDenied(_ error: NWError) -> Bool {
    if case .dns(let code) = error { return code == policyDenied }
    return false
  }
}

/// Flutter's scene delegate, plus the fold of a foldable screen.
///
/// Flutter's iOS embedder reports no display features, so a page laid across
/// the opened iPhone Duo cannot know where its screen folds. This adds a probe
/// to the Flutter view that does (`FoldProbeView`) and hands the answer to Dart
/// on `cupola/fold`, where it becomes a `DisplayFeature` like Android's own.
///
/// It also keeps the files iOS opens Cupola with (`OpenedFilesChannel`), at
/// launch and while it runs, before Flutter passes their addresses on.
class SceneDelegate: FlutterSceneDelegate {
  private var foldProbe: UIView?

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    OpenedFilesChannel.hold(connectionOptions.urlContexts)
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    // Before Flutter's first frame. The launch view itself stays the dark room
    // whatever the app's theme (the system draws it before any code runs); this
    // sets the window's style, which the system sheets and keyboard follow.
    AppearanceChannel.applyStored(to: window)
    guard #available(iOS 27.1, *),
      let controller = window?.rootViewController as? FlutterViewController
    else { return }
    let probe = FoldProbeView(messenger: controller.binaryMessenger)
    probe.frame = controller.view.bounds
    probe.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    controller.view.addSubview(probe)
    foldProbe = probe
  }

  override func scene(
    _ scene: UIScene,
    openURLContexts URLContexts: Set<UIOpenURLContext>
  ) {
    OpenedFilesChannel.hold(URLContexts)
    super.scene(scene, openURLContexts: URLContexts)
  }
}

/// An invisible view the size of the Flutter view that watches the hinge.
///
/// It reports where the screen folds, in the Flutter view's own points: the
/// middle of the screen's long side, the only place a fold can be, converted
/// from the screen's coordinates so a window that does not fill the screen
/// still gets the fold where it really is (or none, when it lies outside).
/// It reports again on every hinge update and every layout, which is where a
/// rotation or a resized window arrives. Nil while the device is closed, has
/// no hinge, or the fold misses the window.
@available(iOS 27.1, *)
private final class FoldProbeView: UIView {
  private let channel: FlutterMethodChannel
  private var hinge: UIHinge?
  private var lastSent: [String: Any]?
  private var sentOnce = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "cupola/fold", binaryMessenger: messenger)
    super.init(frame: .zero)
    isUserInteractionEnabled = false
    isHidden = true
    addInteraction(
      UIHingeInteraction { [weak self] _, update in
        self?.hinge = update.hinge
        self?.report()
      })
    // Dart asks once it is listening, so an answer sent before the engine ran
    // its first frame is not lost.
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "current" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self?.fold())
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func layoutSubviews() {
    super.layoutSubviews()
    report()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    report()
  }

  private func report() {
    let current = fold()
    let same = (current as NSDictionary?)?.isEqual(lastSent) ?? (lastSent == nil)
    if sentOnce && same { return }
    sentOnce = true
    lastSent = current
    channel.invokeMethod("changed", arguments: current)
  }

  private func fold() -> [String: Any]? {
    guard let hinge, hinge.status != .closed, hinge.status != .unknown,
      let screen = window?.windowScene?.screen
    else { return nil }
    let bounds = screen.bounds
    let vertical = bounds.width >= bounds.height
    let line =
      vertical
      ? (CGPoint(x: bounds.midX, y: bounds.minY), CGPoint(x: bounds.midX, y: bounds.maxY))
      : (CGPoint(x: bounds.minX, y: bounds.midY), CGPoint(x: bounds.maxX, y: bounds.midY))
    let start = convert(line.0, from: screen.coordinateSpace)
    let end = convert(line.1, from: screen.coordinateSpace)
    let at = vertical ? start.x : start.y
    let extent = vertical ? self.bounds.width : self.bounds.height
    guard at > 0, at < extent else { return nil }
    return [
      "axis": vertical ? "vertical" : "horizontal",
      "at": Double(at),
      "from": Double(vertical ? min(start.y, end.y) : min(start.x, end.x)),
      "to": Double(vertical ? max(start.y, end.y) : max(start.x, end.x)),
      "flat": hinge.status == .fullyOpen,
    ]
  }
}
