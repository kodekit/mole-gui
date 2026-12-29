// Drives the built app through the macOS Accessibility API, for scripts/ui-test.sh.
//
//   UIDriver wait <id> [seconds]          until the element exists
//   UIDriver gone <id> [seconds]          until it does not
//   UIDriver expect <id> <text> [seconds] until its text contains <text>
//   UIDriver click <id> [seconds]         press it once it is enabled
//   UIDriver disabled <id>                succeed if it exists and is disabled
//   UIDriver type <id> <text>             set a text field's value
//   UIDriver text <id>                    print its text
//   UIDriver shot <file.png>              capture the app window
//   UIDriver tree                         print every identified element
//
// <id> is an accessibility identifier, or "title:<text>" for a button of an open dialog.
import AppKit
import ApplicationServices

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("UIDriver: \(message)\n".utf8))
    exit(1)
}

func attribute<Value>(_ element: AXUIElement, _ name: String, as type: Value.Type = Value.self) -> Value? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value as? Value
}

func text(of element: AXUIElement) -> String {
    let own = [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute]
        .compactMap { attribute(element, $0, as: String.self) }.filter { !$0.isEmpty }
    return own.joined(separator: " ")
}

func walk(_ element: AXUIElement, _ visit: (AXUIElement) -> Bool) -> AXUIElement? {
    if visit(element) { return element }
    for child in attribute(element, kAXChildrenAttribute, as: [AXUIElement].self) ?? [] {
        if let found = walk(child, visit) { return found }
    }
    return nil
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let action = arguments.first else { fail("no action") }
guard AXIsProcessTrusted() else { fail("no Accessibility permission") }
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.kodekit.mole-gui").first else {
    fail("the app is not running")
}
let root = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(root, 5)

func find(_ id: String) -> AXUIElement? {
    if id.hasPrefix("title:") {
        let title = String(id.dropFirst(6))
        // Only inside a dialog: the button that opened it can have the same title.
        let dialog = walk(root) {
            attribute($0, kAXRoleAttribute, as: String.self) == kAXSheetRole
                || attribute($0, kAXSubroleAttribute, as: String.self) == kAXDialogSubrole
        }
        return dialog.flatMap { walk($0) {
            attribute($0, kAXRoleAttribute, as: String.self) == kAXButtonRole && text(of: $0).contains(title)
        } }
    }
    return walk(root) { attribute($0, kAXIdentifierAttribute, as: String.self) == id }
}

func poll<Value>(_ seconds: Double, _ body: () -> Value?) -> Value? {
    let deadline = Date().addingTimeInterval(seconds)
    repeat {
        if let value = body() { return value }
        usleep(150_000)
    } while Date() < deadline
    return nil
}

func argument(_ index: Int) -> String {
    guard arguments.indices.contains(index) else { fail("missing argument for \(action)") }
    return arguments[index]
}
func seconds(_ index: Int) -> Double { arguments.indices.contains(index) ? Double(arguments[index]) ?? 15 : 15 }
func isEnabled(_ element: AXUIElement) -> Bool { attribute(element, kAXEnabledAttribute, as: Bool.self) ?? true }

switch action {
case "wait":
    if poll(seconds(2), { find(argument(1)) }) == nil { fail("\(argument(1)) did not appear") }
case "gone":
    if poll(seconds(2), { find(argument(1)) == nil ? true : nil }) == nil { fail("\(argument(1)) is still there") }
case "expect":
    let wanted = argument(2)
    if poll(seconds(3), { find(argument(1)).flatMap { text(of: $0).contains(wanted) ? true : nil } }) == nil {
        fail("\(argument(1)) is \"\(find(argument(1)).map(text) ?? "missing")\", expected \"\(wanted)\"")
    }
case "click":
    guard let element = poll(seconds(2), { find(argument(1)).flatMap { isEnabled($0) ? $0 : nil } }) else {
        fail("\(argument(1)) is missing or disabled")
    }
    let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
    // A press that opens a modal panel, or closes the dialog the button is in, reports an
    // error although it worked. The next step of the test shows whether it did.
    if ![.success, .cannotComplete, .attributeUnsupported, .invalidUIElement].contains(result) { fail("press \(argument(1)) failed: \(result.rawValue)") }
case "disabled":
    guard let element = poll(5, { find(argument(1)) }) else { fail("\(argument(1)) is missing") }
    if isEnabled(element) { fail("\(argument(1)) is enabled") }
case "type":
    guard let element = poll(15, { find(argument(1)) }) else { fail("\(argument(1)) is missing") }
    AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    let result = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, argument(2) as CFString)
    if result != .success { fail("typing failed: \(result.rawValue)") }
case "text":
    guard let element = find(argument(1)) else { fail("\(argument(1)) is missing") }
    print(text(of: element))
case "shot":
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let id = windows.first {
        $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0
    }?[kCGWindowNumber as String] as? Int
    guard let id else { fail("no window on screen") }
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-o", "-l", "\(id)", argument(1)]
    try capture.run()
    capture.waitUntilExit()
    if capture.terminationStatus != 0 { fail("screencapture failed") }
case "tree":
    _ = walk(root) { element in
        if let id = attribute(element, kAXIdentifierAttribute, as: String.self), !id.isEmpty {
            print("\(id)\t\(attribute(element, kAXRoleAttribute, as: String.self) ?? "")\t\(isEnabled(element) ? "" : "disabled ")\(text(of: element).prefix(160))")
        }
        return false
    }
default:
    fail("unknown action \(action)")
}
