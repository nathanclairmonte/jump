// drives one Jump process through the macOS accessibility tree. every call is scoped to a pid,
// so the user's installed Jump is never read or pressed even though it has the same name.
// invoked through `jumpctl ui ...`, which supplies the pid. run with no arguments for usage.

import AppKit
import ApplicationServices

let usage = """
usage: axdrive <pid> <command> [options]

  tree                         print every accessible element: role, name, value, state
  idle                         print seconds since a person last used the keyboard or pointer
  windows                      list on-screen windows: id, title, size
  press  <match>               perform the accessibility press action
  click  <match>               click the element with the pointer
  hover  <match>               move the pointer onto the element and leave it there
  drag   <match> --to TEXT [--escape]
                               press the element, move onto the element named with
                               TEXT, and release.
                               --escape presses Escape before the release
  set    <match> --value TEXT  replace a text field's value
  wait   <match> [--gone] [--timeout SECONDS]
  type   TEXT                  type characters into the focused Jump field
  key    COMBO                 send a key, such as Return, Escape, Tab, Down or Meta+W
  hotkey COMBO                 press a global shortcut, such as Ctrl+Alt+Shift+F12
  state                        print whether Jump is the active app, and its key window
  tray   ITEM                  choose an item from Jump's menu bar menu
  shot   PATH                  capture one window as a PNG

match options (combine to narrow):
  --role ROLE       button, textfield, text, checkbox, menuitem, popup, image, ...
  --name TEXT       exact accessible name, or exact text for static text
  --contains TEXT   substring of the name or value
  --row TEXT        prefer the match on the same visual row as this exact text
  --nth N           pick the Nth match, from 0
  --window NAME     look only in launcher or settings; also narrows tree
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

// ---------------------------------------------------------------------------
// accessibility tree
// ---------------------------------------------------------------------------

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func string(_ element: AXUIElement, _ name: String) -> String? {
    guard let raw = attribute(element, name) else { return nil }
    if let text = raw as? String { return text.isEmpty ? nil : text }
    if let number = raw as? NSNumber { return number.stringValue }
    return nil
}

func children(_ element: AXUIElement) -> [AXUIElement] {
    (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

struct Node {
    let element: AXUIElement
    let depth: Int
    let role: String
    let name: String?
    let value: String?
    let enabled: Bool
    let focused: Bool
    let frame: CGRect

    func lifted() -> Node {
        Node(element: element, depth: depth - 1, role: role, name: name, value: value,
             enabled: enabled, focused: focused, frame: frame)
    }
}

func frame(_ element: AXUIElement) -> CGRect {
    var origin = CGPoint.zero
    var size = CGSize.zero
    if let raw = attribute(element, kAXPositionAttribute) {
        AXValueGetValue(raw as! AXValue, .cgPoint, &origin)
    }
    if let raw = attribute(element, kAXSizeAttribute) {
        AXValueGetValue(raw as! AXValue, .cgSize, &size)
    }
    return CGRect(origin: origin, size: size)
}

func describe(_ element: AXUIElement, depth: Int) -> Node {
    let role = (string(element, kAXRoleAttribute) ?? "AXUnknown")
        .replacingOccurrences(of: "AX", with: "").lowercased()
    let value = string(element, kAXValueAttribute)
    var name = string(element, kAXDescriptionAttribute) ?? string(element, kAXTitleAttribute)
    if name == nil, role == "statictext" { name = value }
    if name == nil { name = string(element, "AXPlaceholderValue") }
    // a button whose label is plain text exposes it only on its text children.
    if name == nil, ["button", "menuitem", "popupbutton", "link", "disclosuretriangle"].contains(role) {
        let text = texts(element).joined(separator: " ")
        if !text.isEmpty { name = text }
    }
    return Node(
        element: element, depth: depth, role: role, name: name, value: value,
        enabled: (attribute(element, kAXEnabledAttribute) as? Bool) ?? true,
        focused: (attribute(element, kAXFocusedAttribute) as? Bool) ?? false,
        frame: frame(element))
}

func texts(_ element: AXUIElement) -> [String] {
    children(element).flatMap { child -> [String] in
        if string(child, kAXRoleAttribute) == "AXStaticText" {
            return [string(child, kAXValueAttribute)].compactMap { $0 }
        }
        return texts(child)
    }
}

// one visible label often arrives as several static texts, split by React interpolation or by
// the search highlight. fold them back so names match what a user reads.
func foldTexts(_ nodes: [Node]) -> [Node] {
    nodes.reduce(into: []) { folded, node in
        guard node.role == "statictext", let last = folded.last, last.role == "statictext",
              abs(last.frame.midY - node.frame.midY) < 3,
              abs(last.frame.maxX - node.frame.minX) < 2
        else { return folded.append(node) }
        let text = (last.name ?? "") + (node.name ?? "")
        folded[folded.count - 1] = Node(
            element: last.element, depth: last.depth, role: last.role, name: text, value: text,
            enabled: true, focused: false, frame: last.frame.union(node.frame))
    }
}

func walk(_ element: AXUIElement, depth: Int, into nodes: inout [Node]) {
    let node = describe(element, depth: depth)
    let below = foldTexts(children(element).map { describe($0, depth: depth + 1) })
    // unnamed groups are layout, so lift their contents instead of printing them.
    let layout = node.role == "group" && node.name == nil
    if !layout { nodes.append(node) }
    for child in below {
        if child.role == "statictext" {
            nodes.append(layout ? child.lifted() : child)
        } else {
            walk(child.element, depth: layout ? depth : depth + 1, into: &nodes)
        }
    }
}

let windowTitles = ["launcher": "Jump", "settings": "Jump Settings"]

func windowTitle(_ options: Options) -> String? {
    options.named["window"].map { name in
        guard let title = windowTitles[name] else { fail("--window takes launcher or settings") }
        return title
    }
}

func snapshot(_ app: AXUIElement, _ options: Options) -> [Node] {
    let title = windowTitle(options)
    var nodes: [Node] = []
    for window in (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
        // AppKit briefly lists helper windows with no role while Jump is activating.
        if string(window, kAXRoleAttribute) != kAXWindowRole { continue }
        if let title, string(window, kAXTitleAttribute) != title { continue }
        walk(window, depth: 0, into: &nodes)
    }
    return nodes
}

func line(_ node: Node) -> String {
    var out = String(repeating: "  ", count: node.depth) + node.role
    if let name = node.name { out += " \"\(name)\"" }
    if let value = node.value, value != node.name { out += " value=\"\(value)\"" }
    if !node.enabled { out += " disabled" }
    if node.focused { out += " focused" }
    return out
}

// ---------------------------------------------------------------------------
// options and matching
// ---------------------------------------------------------------------------

struct Options {
    var positional: [String] = []
    var named: [String: String] = [:]
    var gone = false
    var escape = false

    init(_ raw: [String]) {
        var rest = raw[...]
        while let next = rest.popFirst() {
            if next == "--gone" {
                gone = true
            } else if next == "--escape" {
                escape = true
            } else if next.hasPrefix("--") {
                guard let value = rest.popFirst() else { fail("\(next) needs a value") }
                named[String(next.dropFirst(2))] = value
            } else {
                positional.append(next)
            }
        }
        let known: Set = ["role", "name", "contains", "row", "nth", "value", "timeout", "window", "to"]
        for key in named.keys where !known.contains(key) { fail("unknown option --\(key)") }
    }
}

let roleAliases = ["text": "statictext", "popup": "popupbutton", "switch": "checkbox"]

func matches(_ nodes: [Node], _ options: Options) -> [Node] {
    let role = options.named["role"].map { roleAliases[$0.lowercased()] ?? $0.lowercased() }
    var found = nodes.filter { node in
        if let role, node.role != role { return false }
        if let name = options.named["name"], node.name != name { return false }
        if let part = options.named["contains"] {
            let haystack = [node.name, node.value].compactMap { $0 }
            if !haystack.contains(where: { $0.contains(part) }) { return false }
        }
        return true
    }
    if let row = options.named["row"] {
        guard let anchor = nodes.first(where: { $0.role == "statictext" && $0.name == row }) else {
            return []
        }
        // the web view flattens unlabelled containers, so the visual row is the only link
        // between a project's name and its icon buttons.
        found = found.filter { abs($0.frame.midY - anchor.frame.midY) < 34 }
            .sorted { distance($0, anchor) < distance($1, anchor) }
    }
    if let nth = options.named["nth"].flatMap(Int.init) {
        return nth < found.count ? [found[nth]] : []
    }
    return found
}

func distance(_ node: Node, _ anchor: Node) -> CGFloat {
    // controls sit to the right of the name they belong to, so a control on the left belongs
    // to the previous card.
    let dx = node.frame.midX - anchor.frame.minX
    return dx >= 0 ? dx : 10_000 - dx
}

func requireMatch(_ app: AXUIElement, _ options: Options) -> Node {
    if options.named.keys.filter({ ["role", "name", "contains"].contains($0) }).isEmpty {
        fail("give at least one of --role, --name or --contains")
    }
    // menus and dialogs animate in, so give the target a moment before calling it missing.
    var found = matches(snapshot(app, options), options)
    let deadline = Date().addingTimeInterval(2)
    while found.isEmpty, Date() < deadline {
        usleep(100_000)
        found = matches(snapshot(app, options), options)
    }
    guard let first = found.first else { fail("no element matches \(options.named)") }
    if found.count > 1, options.named["row"] == nil {
        fail("\(found.count) elements match \(options.named); add --row or --nth:\n"
            + found.map { "  " + line($0).trimmingCharacters(in: .whitespaces) }.joined(separator: "\n"))
    }
    return first
}

// ---------------------------------------------------------------------------
// background input
// ---------------------------------------------------------------------------

// set by jumpctl when background.m is loaded into Jump. without it, input goes through the
// shared keyboard and pointer, and Jump has to be in front.
let inputSocket = ProcessInfo.processInfo.environment["JUMP_INPUT_SOCKET"]

func ask(_ words: [String]) -> String {
    let path = inputSocket ?? ""
    let client = socket(AF_UNIX, SOCK_STREAM, 0)
    var limit = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) { room in
        room.copyBytes(from: path.utf8.prefix(room.count - 1))
    }
    let connected = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(client, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard connected == 0 else { fail("Jump is not listening for background input on \(path)") }
    let line = Array(words.joined(separator: "\u{1f}").utf8)
    write(client, line, line.count)
    var buffer = [UInt8](repeating: 0, count: 4096)
    let length = read(client, &buffer, buffer.count)
    close(client)
    guard length > 0 else { fail("Jump did not answer. see `jumpctl data log`") }
    let reply = String(decoding: buffer[..<length], as: UTF8.self)
    if reply.hasPrefix("error: ") { fail(String(reply.dropFirst(7))) }
    return reply
}

func windowName(_ element: AXUIElement) -> String {
    // web content does not reliably report its window, so climb to it.
    var current = element
    while string(current, kAXRoleAttribute) != kAXWindowRole {
        guard let parent = attribute(current, kAXParentAttribute) else { return "" }
        current = parent as! AXUIElement
    }
    return string(current, kAXTitleAttribute) ?? ""
}

func point(_ command: String, at node: Node) {
    // WebKit merges moves that arrive together, so without the pauses the page would see an arrival
    // but no movement
    for offset in [2.0, 1.0, 0.0] {
        _ = ask(["hover", windowName(node.element), "\(node.frame.midX - offset)", "\(node.frame.midY)"])
        usleep(30_000)
    }
    if command == "click" {
        _ = ask(["click", windowName(node.element), "\(node.frame.midX)", "\(node.frame.midY)"])
    }
    usleep(command == "click" ? 180_000 : 120_000)
}

func drag(_ node: Node, to target: Node, escape: Bool) {
    let window = windowName(node.element)
    let start = CGPoint(x: node.frame.midX, y: node.frame.midY)
    let end = CGPoint(x: target.frame.midX, y: target.frame.midY)
    func step(_ name: String, _ point: CGPoint) {
        _ = ask([name, window, "\(point.x)", "\(point.y)"])
        // WebKit merges moves that arrive together
        usleep(30_000)
    }
    step("press", start)
    // Jump ignores a drag shorter than 4 points, and a drop in the same place has no other movement
    let pastThreshold: CGFloat = 6
    step("drag", CGPoint(x: start.x + pastThreshold, y: start.y + pastThreshold))
    for part in 1...8 {
        let share = CGFloat(part) / 8
        step("drag", CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share))
    }
    if escape { sendKey("Escape") }
    step("release", end)
}

func sendKey(_ combo: String) {
    let (code, flags) = parseCombo(combo)
    _ = ask(["key", "\(code)", characters(code, flags), "\(modifiers(code, flags))"])
    usleep(120_000)
}

// the characters AppKit puts in a key event, which WebKit reads alongside the key code.
func characters(_ code: CGKeyCode, _ flags: CGEventFlags) -> String {
    let special: [CGKeyCode: Int] = [
        36: 0x0D, 48: 0x09, 49: 0x20, 51: 0x7F, 53: 0x1B, 43: 0x2C,
        126: NSUpArrowFunctionKey, 125: NSDownArrowFunctionKey,
        123: NSLeftArrowFunctionKey, 124: NSRightArrowFunctionKey,
    ]
    if let scalar = special[code].flatMap(UnicodeScalar.init) { return String(scalar) }
    let name = keyCodes.first { $0.value == code }?.key ?? ""
    if name.count > 1, let number = Int(name.dropFirst()),
       let scalar = UnicodeScalar(NSF1FunctionKey + number - 1) { return String(scalar) }
    return flags.contains(.maskShift) ? name.uppercased() : name
}

func modifiers(_ code: CGKeyCode, _ flags: CGEventFlags) -> UInt {
    // CGEvent and NSEvent share these bits. AppKit also marks arrows as keypad keys.
    var bits = UInt(flags.rawValue)
    if (123...126).contains(code) {
        bits |= NSEvent.ModifierFlags.numericPad.rawValue | NSEvent.ModifierFlags.function.rawValue
    }
    return bits
}

// ---------------------------------------------------------------------------
// shared keyboard and pointer
// ---------------------------------------------------------------------------

let keyCodes: [String: CGKeyCode] = [
    "return": 36, "enter": 36, "tab": 48, "space": 49, "backspace": 51, "escape": 53, "esc": 53,
    "left": 123, "right": 124, "down": 125, "up": 126, "comma": 43,
    "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101,
    "f10": 109, "f11": 103, "f12": 111,
    "a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3, "g": 5, "h": 4, "i": 34, "j": 38, "k": 40,
    "l": 37, "m": 46, "n": 45, "o": 31, "p": 35, "q": 12, "r": 15, "s": 1, "t": 17, "u": 32,
    "v": 9, "w": 13, "x": 7, "y": 16, "z": 6,
]

func parseCombo(_ combo: String) -> (CGKeyCode, CGEventFlags) {
    var flags = CGEventFlags()
    var code: CGKeyCode?
    for part in combo.lowercased().split(separator: "+") {
        switch part {
        case "ctrl": flags.insert(.maskControl)
        case "alt": flags.insert(.maskAlternate)
        case "shift": flags.insert(.maskShift)
        case "meta", "cmd": flags.insert(.maskCommand)
        default:
            guard let known = keyCodes[String(part)] else { fail("unknown key \(part)") }
            code = known
            // a real keyboard marks function keys with fn, and the system hotkey match needs it.
            if part.first == "f", part.count > 1 { flags.insert(.maskSecondaryFn) }
        }
    }
    guard let code else { fail("\(combo) has no key") }
    return (code, flags)
}

func keyEvents(_ code: CGKeyCode, _ flags: CGEventFlags, text: String? = nil) -> [CGEvent] {
    [true, false].map { down in
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
            fail("could not create a key event")
        }
        event.flags = flags
        if let text {
            let units = Array(text.utf16)
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        }
        return event
    }
}

func isFront(_ pid: pid_t) -> Bool {
    // AppKit's own frontmost value goes stale in a process with no run loop.
    var front: CFTypeRef?
    let app = AXUIElementCreateApplication(pid)
    AXUIElementCopyAttributeValue(app, kAXFrontmostAttribute as CFString, &front)
    return (front as? Bool) ?? false
}

// a person who clicks or types in Jump has it in front. without this, another app covering the
// window pauses its web animations, so dialogs never finish closing and keys go nowhere.
func bringToFront(_ pid: pid_t) {
    if inputSocket != nil || isFront(pid) { return }
    guard !windows(pid).isEmpty else {
        fail("Jump has no open window, so it cannot take input. run `jumpctl show` first.")
    }
    AXUIElementSetAttributeValue(
        AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    let deadline = Date().addingTimeInterval(2)
    while !isFront(pid) {
        if Date() > deadline { fail("could not bring Jump to the front") }
        usleep(50_000)
    }
    usleep(250_000)
}

// a key that closes the launcher also gives up focus, so `key` checks before it sends and
// `type` checks after.
func requireStillFront(_ pid: pid_t) {
    if !isFront(pid) {
        fail("another app took focus, so Jump missed keys. someone may be using this Mac. start the journey again.")
    }
}

// ---------------------------------------------------------------------------
// windows
// ---------------------------------------------------------------------------

struct Window { let id: Int; let title: String; let bounds: CGRect }

func windows(_ pid: pid_t) -> [Window] {
    let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
    return (raw ?? []).compactMap { info in
        guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
              let id = info[kCGWindowNumber as String] as? Int,
              let box = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: box), bounds.height > 60
        else { return nil }
        return Window(id: id, title: info[kCGWindowName as String] as? String ?? "", bounds: bounds)
    }
}

// ---------------------------------------------------------------------------
// commands
// ---------------------------------------------------------------------------

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2, let pid = pid_t(arguments[0]) else {
    print(usage)
    exit(arguments.isEmpty ? 0 : 2)
}
guard AXIsProcessTrusted() else {
    fail("this shell has no Accessibility permission. grant it to the host app in System Settings, Privacy and Security, Accessibility.")
}
guard kill(pid, 0) == 0 else { fail("no process with pid \(pid)") }

let command = arguments[1]
let options = Options(Array(arguments.dropFirst(2)))
let app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 5)

switch command {
case "tree":
    let nodes = snapshot(app, options)
    if nodes.isEmpty { fail("Jump has no open window") }
    nodes.forEach { print(line($0)) }

case "idle":
    let any = CGEventType(rawValue: ~0)!
    print(Int(CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any)))

case "windows":
    windows(pid).forEach {
        print("\($0.id)\t\($0.title)\t\(Int($0.bounds.width))x\(Int($0.bounds.height))")
    }

case "press":
    bringToFront(pid)
    let node = requireMatch(app, options)
    guard node.enabled else { fail("disabled: \(line(node))") }
    let result = AXUIElementPerformAction(node.element, kAXPressAction as CFString)
    guard result == .success else { fail("press failed (\(result.rawValue)): \(line(node))") }
    print("pressed \(line(node).trimmingCharacters(in: .whitespaces))")

case "click":
    bringToFront(pid)
    let node = requireMatch(app, options)
    if inputSocket != nil {
        point("click", at: node)
        print("clicked \(line(node).trimmingCharacters(in: .whitespaces))")
        break
    }
    let point = CGPoint(x: node.frame.midX, y: node.frame.midY)
    let previous = CGEvent(source: nil)?.location
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        let event = CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        // an inherited Control would turn this into a right-click.
        event?.flags = []
        event?.post(tap: .cghidEventTap)
        usleep(60_000)
    }
    // hands the pointer back, since the user may be working on this machine.
    if let previous { CGWarpMouseCursorPosition(previous) }
    print("clicked \(line(node).trimmingCharacters(in: .whitespaces))")

case "hover":
    // the shared pointer belongs to whoever is using the Mac, so only the virtual one can rest.
    guard inputSocket != nil else { fail("hover needs a background launch") }
    let node = requireMatch(app, options)
    point("hover", at: node)
    print("hovering \(line(node).trimmingCharacters(in: .whitespaces))")

case "drag":
    guard inputSocket != nil else { fail("drag needs a background launch") }
    guard let destination = options.named["to"] else { fail("drag needs --to") }
    let node = requireMatch(app, options)
    var place = Options(["--contains", destination])
    place.named["window"] = options.named["window"]
    let target = requireMatch(app, place)
    drag(node, to: target, escape: options.escape)
    print("dragged \(line(node).trimmingCharacters(in: .whitespaces)) to \(line(target).trimmingCharacters(in: .whitespaces))")

case "state":
    print(inputSocket == nil ? "\(isFront(pid) ? "active" : "inactive")" : ask(["state"]))

case "set":
    guard let value = options.named["value"] else { fail("set needs --value") }
    bringToFront(pid)
    let node = requireMatch(app, options)
    // WebKit reports success but drops an empty value while another control has focus.
    AXUIElementSetAttributeValue(node.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    let result = AXUIElementSetAttributeValue(node.element, kAXValueAttribute as CFString, value as CFString)
    guard result == .success else { fail("set failed (\(result.rawValue)): \(line(node))") }
    print("set \(node.role) \"\(node.name ?? "")\" to \"\(value)\"")

case "wait":
    let timeout = options.named["timeout"].flatMap(Double.init) ?? 4
    let deadline = Date().addingTimeInterval(timeout)
    while true {
        let found = matches(snapshot(app, options), options)
        if options.gone ? found.isEmpty : !found.isEmpty {
            print(options.gone ? "gone" : "found \(line(found[0]).trimmingCharacters(in: .whitespaces))")
            break
        }
        if Date() > deadline {
            fail("timed out after \(timeout)s waiting for \(options.named)\(options.gone ? " to go" : "")"
                + (inputSocket != nil || isFront(pid) ? "" : ". another app is in front, which pauses covered Jump windows"))
        }
        usleep(100_000)
    }

case "type":
    guard let text = options.positional.first else { fail("type needs text") }
    bringToFront(pid)
    if inputSocket != nil {
        for character in text { _ = ask(["key", "0", String(character), "0"]) }
        usleep(60_000)
        print("typed \"\(text)\"")
        break
    }
    for character in text {
        keyEvents(0, [], text: String(character)).forEach { $0.postToPid(pid) }
        usleep(15_000)
    }
    requireStillFront(pid)
    print("typed \"\(text)\"")

case "key":
    guard let combo = options.positional.first else { fail("key needs a combo") }
    bringToFront(pid)
    if inputSocket != nil {
        sendKey(combo)
        print("sent \(combo)")
        break
    }
    let (code, flags) = parseCombo(combo)
    requireStillFront(pid)
    keyEvents(code, flags).forEach { $0.postToPid(pid) }
    usleep(120_000)
    print("sent \(combo)")

case "hotkey":
    guard let combo = options.positional.first else { fail("hotkey needs a combo") }
    let (code, flags) = parseCombo(combo)
    if inputSocket != nil {
        // Carbon's modifier bits, which Jump's registration uses.
        let carbon = [(CGEventFlags.maskCommand, 0x100), (.maskShift, 0x200), (.maskAlternate, 0x800),
                      (.maskControl, 0x1000)].filter { flags.contains($0.0) }.reduce(0) { $0 + $1.1 }
        _ = ask(["hotkey", "\(code)", "\(carbon)"])
        usleep(250_000)
        print("pressed \(combo) inside Jump")
        break
    }
    // presses and releases each modifier as a keyboard does. setting flags on the key alone
    // leaves macOS believing they are still held, which turns the user's next click into a
    // Control-click.
    let modifiers: [(CGKeyCode, CGEventFlags)] = [
        (59, .maskControl), (58, .maskAlternate), (56, .maskShift), (55, .maskCommand),
    ].filter { flags.contains($0.1) }
    var held = CGEventFlags()
    func post(_ code: CGKeyCode, _ down: Bool, _ flags: CGEventFlags) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        usleep(15_000)
    }
    for (code, flag) in modifiers { held.insert(flag); post(code, true, held) }
    post(code, true, flags)
    post(code, false, flags)
    for (code, flag) in modifiers.reversed() { held.remove(flag); post(code, false, held) }
    usleep(250_000)
    print("posted \(combo) system-wide")

case "tray":
    guard let item = options.positional.first else { fail("tray needs an item name") }
    if inputSocket != nil {
        _ = ask(["tray", item])
        usleep(300_000)
        print("chose menu bar item \"\(item)\"")
        break
    }
    guard let raw = attribute(app, "AXExtrasMenuBar") else { fail("Jump has no menu bar item") }
    guard let extra = children(raw as! AXUIElement).first else { fail("Jump has no menu bar item") }
    // pressing a status item blocks until its menu closes, so the timeout is expected.
    AXUIElementSetMessagingTimeout(extra, 0.5)
    AXUIElementPerformAction(extra, kAXPressAction as CFString)
    usleep(300_000)
    let entries = children(extra).flatMap(children)
    guard let target = entries.first(where: { string($0, kAXTitleAttribute) == item }) else {
        AXUIElementPerformAction(extra, kAXCancelAction as CFString)
        fail("no menu item \"\(item)\"; found \(entries.compactMap { string($0, kAXTitleAttribute) })")
    }
    AXUIElementPerformAction(target, kAXPressAction as CFString)
    print("chose menu bar item \"\(item)\"")

case "shot":
    guard let path = options.positional.first else { fail("shot needs a path") }
    let open = windows(pid)
    let target = windowTitle(options).map { title in open.first { $0.title == title } } ?? open.first
    guard let target else { fail("that window is not on screen") }
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-o", "-l", String(target.id), path]
    try capture.run()
    capture.waitUntilExit()
    guard capture.terminationStatus == 0, FileManager.default.fileExists(atPath: path) else {
        fail("screencapture failed")
    }
    print("captured \"\(target.title)\" to \(path)")

default:
    print(usage)
    exit(2)
}
