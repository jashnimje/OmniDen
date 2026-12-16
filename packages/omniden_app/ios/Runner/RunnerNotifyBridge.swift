import Foundation
import UserNotifications

#if os(iOS)
  import Flutter
  import UIKit
#else
  import FlutterMacOS
#endif

/// Notifications from automations on iOS and macOS, on the omniden/notify
/// channel that NotifyBridge.kt answers on Android (`notifier.dart`):
/// `post` shows one, `ask` shows a question with one action per answer or
/// a reply box, and `cancel` takes one down. An answer goes back to Dart as
/// `answer {askId, answer}`, which sends it to the engine. On iOS a tap
/// opens the notification's omniden:// link. Shared by the iOS and macOS
/// apps.
final class NotifyBridge: NSObject, UNUserNotificationCenterDelegate {
  static let channelName = "omniden/notify"
  private static let askPrefix = "ask/"
  private static let replyAction = "reply"

  private let channel: FlutterMethodChannel
  private let center = UNUserNotificationCenter.current()
  /// The categories of the questions on screen, by ask id. iOS and macOS
  /// take the whole set each time one changes.
  private var askCategories: [String: UNNotificationCategory] = [:]
  private var allowed: Bool?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    super.init()
    center.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "post":
        self.post(args)
        result(nil)
      case "ask":
        self.ask(args)
        result(nil)
      case "cancel":
        if let id = args["id"] as? Int { self.cancel(id) }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Asks once whether notifications may show, then remembers the answer.
  private func whenAllowed(_ then: @escaping () -> Void) {
    if allowed == true { return then() }
    if allowed == false { return }
    center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
      DispatchQueue.main.async {
        self?.allowed = granted
        if granted { then() }
      }
    }
  }

  private func content(_ args: [String: Any]) -> UNMutableNotificationContent {
    let content = UNMutableNotificationContent()
    content.title = args["title"] as? String ?? "Omni Den"
    if let body = args["body"] as? String { content.body = body }
    content.sound = .default
    if let channel = args["channel"] as? String { content.threadIdentifier = channel }
    var info: [String: Any] = [:]
    if let link = args["link"] as? String { info["link"] = link }
    content.userInfo = info
    return content
  }

  private func post(_ args: [String: Any]) {
    guard let id = args["id"] as? Int else { return }
    let content = self.content(args)
    whenAllowed { [weak self] in
      self?.center.add(UNNotificationRequest(identifier: "\(id)", content: content, trigger: nil))
    }
  }

  private func ask(_ args: [String: Any]) {
    guard let id = args["id"] as? Int, let askId = args["askId"] as? String else { return }
    let content = self.content(args)
    content.userInfo["askId"] = askId
    let category = Self.askPrefix + askId
    var actions: [UNNotificationAction] = []
    if args["reply"] as? Bool == true {
      actions.append(
        UNTextInputNotificationAction(
          identifier: Self.replyAction, title: "Reply", options: [],
          textInputButtonTitle: "Send",
          textInputPlaceholder: args["hint"] as? String ?? ""))
    }
    let answers = (args["actions"] as? [String] ?? []) + (args["chooser"] as? [String] ?? [])
    for (i, answer) in answers.enumerated() {
      actions.append(UNNotificationAction(identifier: "answer/\(i)", title: answer, options: []))
    }
    content.categoryIdentifier = category
    content.userInfo["answers"] = answers
    askCategories[askId] = UNNotificationCategory(
      identifier: category, actions: actions, intentIdentifiers: [], options: [])
    center.setNotificationCategories(Set(askCategories.values))
    whenAllowed { [weak self] in
      self?.center.add(UNNotificationRequest(identifier: "\(id)", content: content, trigger: nil))
    }
    if let timeout = args["timeoutMs"] as? Int, timeout > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(timeout)) { [weak self] in
        self?.cancel(id)
        self?.forget(askId)
      }
    }
  }

  private func cancel(_ id: Int) {
    center.removeDeliveredNotifications(withIdentifiers: ["\(id)"])
    center.removePendingNotificationRequests(withIdentifiers: ["\(id)"])
  }

  private func forget(_ askId: String) {
    if askCategories.removeValue(forKey: askId) != nil {
      center.setNotificationCategories(Set(askCategories.values))
    }
  }

  /// Shows a notification as a banner while the app is in front too.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    let action = response.actionIdentifier
    if let askId = info["askId"] as? String {
      var answer: String?
      if let typed = response as? UNTextInputNotificationResponse {
        answer = typed.userText
      } else if action.hasPrefix("answer/"), let index = Int(action.dropFirst("answer/".count)),
        let answers = info["answers"] as? [String], answers.indices.contains(index)
      {
        answer = answers[index]
      }
      if let answer = answer {
        channel.invokeMethod("answer", arguments: ["askId": askId, "answer": answer])
        forget(askId)
        completionHandler()
        return
      }
    }
    #if os(iOS)
      // The app's own omniden:// link opens the automation it is about. On
      // macOS the click brings the app to the front, which is all it needs.
      if action == UNNotificationDefaultActionIdentifier, let link = info["link"] as? String,
        let url = URL(string: link)
      {
        UIApplication.shared.open(url)
      }
    #endif
    completionHandler()
  }
}
