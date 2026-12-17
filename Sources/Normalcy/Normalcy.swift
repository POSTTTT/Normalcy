import AppKit
import Carbon
import Combine
import CoreAudio
import SwiftUI

// Commands (default triggers, editable in Settings):
//   o <app>        open/launch app            e.g. o Safari
//   t <app>        switch to running app      e.g. t saf
//   d <1-9|h|l>    go to desktop N / left / right
//   mwd <1-9|h|l>  move focused window to desktop N / left / right
//   mt [h|l|k|j|f|c]  move current tab to a new window, optionally placed with a layout
//   nt ct          new / close tab
//   tn tp          next / previous tab
//   ts <h|l>…      previous / next tab as each key is pressed
//   fw bk          forward / back, like a two-finger swipe
//   h l k j        window: left / right / top / bottom half
//   hh jk ll       window: left / center / right third
//   hl lh          window: left / right two thirds
//   f c            window: full / center
//   + -            window: 10% bigger / smaller, staying centered
//   re <h|l|k|j>…  window: narrower / wider / shorter / taller, one step per key
//   s <j|k|h|l>…   scroll the window down / up / left / right as each key is pressed
//   ar <h|j|k|l>…  press the left / down / up / right arrow key as each key is pressed
//   se <h|l|j>…    select a word before / after the cursor, or its line, as each key is pressed
//   cp cu pa sa    copy / cut / paste / select all
//   cp cu <h|l|j|a>  copy / cut to the word's start / end, the cursor's line, or everything
//   ls le          go to the start / end of the line
//   ds [h]         deselect, leaving the cursor at the selection's end (or start)
//   cpw cuw <h|l>  copy / cut the whole word the cursor is in, before or after it
//   cl <label>     click what that label sits on in the front window
//   vol [app] <set 0-100|h j k l…|m|out [device]>   volume, mute, output device; for one app with its name
//   pp nx pv       play / pause, next / previous track, in whatever is playing
//   ff rw          10 seconds forward / back
//   set            open settings
extension Command {
    var isLiveKeys: Bool {
        switch self { case .arrow, .pressKeys: true; default: false }
    }
}

struct KeyPress: Equatable {
    var key: CGKeyCode
    var flags: CGEventFlags
}

enum Command: Equatable {
    // The whole word, even from the middle of it: move to one end, then select to the other.
    // .left the word the cursor is in or just after, .right the one it's in or just before.
    static func wordKeys(_ dir: Action) -> [KeyPress]? {
        let arrow: CGEventFlags = [.maskNumericPad, .maskSecondaryFn]
        let (from, to): (CGKeyCode, CGKeyCode) // kVK_LeftArrow 123, kVK_RightArrow 124
        switch dir {
        case .left: (from, to) = (123, 124)
        case .right: (from, to) = (124, 123)
        default: return nil
        }
        return [KeyPress(key: from, flags: arrow.union(.maskAlternate)), KeyPress(key: to, flags: arrow.union([.maskAlternate, .maskShift]))]
    }

    // Keys that select, the way you would by hand: .left the word before the cursor (or one more
    // word, if a selection is going), .right the word after, .top / .bottom the whole line the
    // cursor is in, without its line break. Used by "cp" / "cu" with a direction, and by "se".
    static func selectKeys(_ dir: Action) -> [KeyPress]? {
        let arrow: CGEventFlags = [.maskNumericPad, .maskSecondaryFn]
        switch dir {
        case .left: return [KeyPress(key: 123, flags: arrow.union([.maskAlternate, .maskShift]))]
        case .right: return [KeyPress(key: 124, flags: arrow.union([.maskAlternate, .maskShift]))]
        case .top, .bottom: return [KeyPress(key: 123, flags: arrow.union(.maskCommand)),
                                    KeyPress(key: 124, flags: arrow.union([.maskCommand, .maskShift]))]
        default: return nil
        }
    }

    case open(String)
    case openPath(String) // a file or folder, from "o fi" / "o fo"
    case focus(String)
    case focusWindow(Action) // the nearest window on this desktop to the left / right / top / bottom
    case ctrlKey(CGKeyCode)
    case moveToDesktop(CGKeyCode)
    case tabToWindow(CGRect?) // optional layout for the new window
    case switchTab(next: Bool)
    case arrow(Action) // an arrow key: .left / .bottom / .top / .right
    case history(forward: Bool)
    case layout(CGRect) // fractions of the screen, top-left origin
    case resize(Int) // steps bigger (or smaller, if negative) around the window's center
    case resizeEdge(CGSize) // steps to move the right and bottom edges out (or in, if negative)
    case scroll(CGSize) // steps right and down (negative: left and up)
    case pointerTo(CGPoint) // global coordinates, top-left origin
    case pointerBy(CGSize) // points right and down
    case click(right: Bool, count: Int)
    case clickAt(CGPoint, right: Bool, count: Int) // global coordinates, top-left origin
    case keys(HotKey) // an app shortcut, pressed in the app in front
    case pressKeys([KeyPress]) // several keys in a row in the app in front, e.g. select a word then copy
    case volume(app: String?, VolumeChange) // nil: the whole Mac
    case media(Media)
    case settings

    static let digitKeys: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25] // kVK_ANSI_1...9

    // Arrow keys type these symbols; they stand for the matching direction command,
    // whatever its trigger has been renamed to.
    static func arrowAction(_ s: String) -> Action? {
        ["←": .left, "→": .right, "↑": .top, "↓": .bottom][s]
    }

    // Enabled command for a typed word: its trigger, an arrow symbol, or two directions
    // in either order making a corner ("kh" = "hk" = ← ↑ = top-left quarter).
    static func lookup(_ word: String, in defs: [CommandDef]) -> CommandDef? {
        if let d = defs.first(where: { $0.enabled && ($0.names.contains(word) || arrowAction(word)?.rawValue == $0.id) }) {
            return d
        }
        // An arrow can stand in for its letter inside a trigger: "←3" = "h3" (left third).
        let spelled = word.map { ch in
            arrowAction(String(ch)).flatMap { a in defs.first { $0.id == a.rawValue }?.trigger } ?? String(ch)
        }.joined()
        if spelled != word, let d = defs.first(where: { $0.enabled && $0.names.contains(spelled) }) { return d }
        guard word.count == 2 else { return nil }
        let corners: [Set<Action>: Action] = [
            [.left, .top]: .topLeft, [.right, .top]: .topRight, [.left, .bottom]: .bottomLeft, [.right, .bottom]: .bottomRight,
        ]
        let dirs = word.compactMap { direction(String($0), in: defs) }
        guard dirs.count == 2, let corner = corners[Set(dirs)] else { return nil }
        return defs.first { $0.enabled && $0.id == corner.rawValue }
    }

    // A single key meaning left/right/top/bottom: an arrow, or that direction key.
    // Works even when the half command itself is switched off.
    static func direction(_ key: String, in defs: [CommandDef]) -> Action? {
        if let a = arrowAction(key) { return a }
        return Action.directions.first { a in defs.first { $0.id == a.rawValue }?.trigger == key }
    }

    static func desktopKey(_ arg: String, _ defs: [CommandDef]) -> CGKeyCode? {
        switch direction(arg, in: defs) {
        case .left: return 123
        case .right: return 124
        default: break
        }
        if let n = Int(arg), (1...9).contains(n) { return digitKeys[n - 1] }
        return nil
    }

    // Fills <left> <right> <up> <down> in help text with the current direction keys.
    static func spell(_ s: String, _ defs: [CommandDef]) -> String {
        zip(["<left>", "<down>", "<up>", "<right>"], Action.directions).reduce(s) { s, p in
            s.replacingOccurrences(of: p.0, with: defs.first { $0.id == p.1.rawValue }?.trigger ?? "")
        }
    }

    // volumeKeys: vol's own keys, as in Settings.
    static func parse(_ input: String, _ defs: [CommandDef], volumeKeys: String = "") -> Command? {
        let s = input.trimmingCharacters(in: .whitespaces)
        let parts = s.split(separator: " ", maxSplits: 1).map(String.init)
        guard let head = parts.first, let def = lookup(head, in: defs) else { return nil }
        let arg = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        if let k = def.shortcut { return arg.isEmpty ? .keys(k) : nil }
        guard let action = Action(rawValue: def.id) else { return nil }
        if !arg.isEmpty, action.argHint == nil { return nil } // "h garbage": it takes no argument
        switch action {
        case .open:
            if input.hasSuffix(" "), ["a", "fi", "fo"].contains(arg) { return nil } // "o fi ": no name yet
            // "o a saf" = "o saf"; "o fi" / "o fo" take the path picked from the list.
            if arg.hasPrefix("a ") { return .open(String(arg.dropFirst(2)).trimmingCharacters(in: .whitespaces)) }
            if arg.hasPrefix("fi ") || arg.hasPrefix("fo ") {
                let path = arg.dropFirst(3).trimmingCharacters(in: .whitespaces)
                return path.hasPrefix("/") || path.hasPrefix("~") ? .openPath(path) : nil
            }
            return arg.isEmpty ? nil : .open(arg)
        case .focus:
            if let d = direction(arg, in: defs) { return .focusWindow(d) }
            return arg.isEmpty ? nil : .focus(arg)
        case .desktop: return desktopKey(arg, defs).map { .ctrlKey($0) }
        case .move: return desktopKey(arg, defs).map { .moveToDesktop($0) }
        case .left, .right, .top, .bottom, .full, .center, .leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds,
             .topLeft, .topRight, .bottomLeft, .bottomRight:
            return layoutRect(action).map { .layout($0) }
        case .tab:
            if arg.isEmpty { return .tabToWindow(nil) }
            // Argument is a window-layout trigger, e.g. "t h" = new window on the left half.
            guard let d = lookup(arg, in: defs),
                  let rect = Action(rawValue: d.id).flatMap(layoutRect) else { return nil }
            return .tabToWindow(rect)
        // Cmd+T / Cmd+W in the app in front, the same path as an app shortcut.
        case .newTab: return .keys(HotKey(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(cmdKey), label: "⌘T"))
        case .closeTab: return .keys(HotKey(keyCode: UInt32(kVK_ANSI_W), modifiers: UInt32(cmdKey), label: "⌘W"))
        case .minimize: return arg.isEmpty ? .keys(HotKey(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(cmdKey), label: "⌘M")) : nil
        case .nextTab: return .switchTab(next: true)
        case .prevTab: return .switchTab(next: false)
        case .forward: return .history(forward: true)
        case .back: return .history(forward: false)
        case .grow: return .resize(1)
        case .shrink: return .resize(-1)
        case .resize: return directionSteps(arg, defs).map { .resizeEdge($0) }
        case .scroll: return directionSteps(arg, defs).map { .scroll($0) }
        case .pointer, .pointerStep:
            // The pointer moves as keys are pressed; Return clicks: "mo" left, "mo r" right, "mo 2" double.
            switch arg {
            case "": return .click(right: false, count: 1)
            case "r": return .click(right: true, count: 1)
            case "2": return .click(right: false, count: 2)
            default: return nil
            }
        // Cmd+C / X / V / A in the app in front, the same path as an app shortcut.
        // Cmd+Left / Right: the start or end of the line the cursor is in.
        case .lineStart, .lineEnd:
            return arg.isEmpty ? .pressKeys([KeyPress(key: action == .lineStart ? 123 : 124, flags: [.maskNumericPad, .maskSecondaryFn, .maskCommand])]) : nil
        // A plain arrow drops the highlight: "ds" leaves the cursor at the selection's end, "ds h" its start.
        case .deselect:
            let dir = arg.isEmpty ? .right : direction(arg, in: defs)
            guard dir == .left || dir == .right else { return nil }
            return .pressKeys([KeyPress(key: dir == .left ? 123 : 124, flags: [.maskNumericPad, .maskSecondaryFn])])
        case .copyWord, .cutWord:
            // "cpw h" / "cpw l": the whole word, even from the middle of it.
            guard let dir = direction(arg, in: defs), let select = wordKeys(dir) else { return nil }
            let copy = action == .copyWord
            return .pressKeys(select + [KeyPress(key: copy ? 8 : 7, flags: .maskCommand)]
                              + (copy ? [KeyPress(key: dir == .right ? 123 : 124, flags: [.maskNumericPad, .maskSecondaryFn])] : []))
        case .copy, .cut:
            let key: CGKeyCode = action == .copy ? 8 : 7 // kVK_ANSI_C, kVK_ANSI_X
            if arg.isEmpty { return .keys(HotKey(keyCode: UInt32(key), modifiers: UInt32(cmdKey), label: action == .copy ? "⌘ C" : "⌘ X")) }
            // "cp a": everything, by Cmd+A. Otherwise from the cursor to the word's start or end, or the line.
            let dir = arg == "a" ? .right : direction(arg, in: defs)
            guard let dir, let select = arg == "a" ? [KeyPress(key: 0, flags: .maskCommand)] : selectKeys(dir) else { return nil } // kVK_ANSI_A
            // After a copy, a plain arrow drops the highlight, leaving the cursor where it was: at the
            // end of the word before it, the start of the word after it, or the end of the line
            // (for "cp a", the end of the text).
            let unselect = action == .copy ? [KeyPress(key: dir == .right && arg != "a" ? 123 : 124, flags: [.maskNumericPad, .maskSecondaryFn])] : []
            return .pressKeys(select + [KeyPress(key: key, flags: .maskCommand)] + unselect)
        case .paste: return .keys(HotKey(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey), label: "⌘ V"))
        case .selectAll: return .keys(HotKey(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey), label: "⌘ A"))
        case .undo: return .keys(HotKey(keyCode: UInt32(kVK_ANSI_Z), modifiers: UInt32(cmdKey), label: "⌘ Z"))
        case .redo: return .keys(HotKey(keyCode: UInt32(kVK_ANSI_Z), modifiers: UInt32(cmdKey | shiftKey), label: "⇧ ⌘ Z"))
        case .arrows, .select: return nil // arrow keys are pressed as keys are typed; Return only closes the bar
        case .tabs: return nil // tabs switch as keys are pressed; Return only closes the bar
        case .hints: return nil // the labels live in the bar; it clicks once one is typed
        case .volume:
            guard let p = volumeParts(arg, defs, volumeKeys) else { return nil }
            switch p.verb {
            case "set": return Int(p.rest).flatMap { (0...100).contains($0) ? .volume(app: p.app, .set($0)) : nil }
            case "m": return p.rest.isEmpty ? .volume(app: p.app, .mute) : nil
            case "out": return p.rest.isEmpty ? nil : .volume(app: p.app, .output(p.rest))
            default:
                // Up raises it, down lowers it, one step per key: "vol kk".
                guard p.rest.isEmpty, let n = volumeSteps(p.verb, defs, volumeKeys) else { return nil }
                return .volume(app: p.app, .step(n))
            }
        case .playPause: return arg.isEmpty ? .media(.playPause) : nil
        case .nextTrack: return arg.isEmpty ? .media(.next) : nil
        case .prevTrack: return arg.isEmpty ? .media(.previous) : nil
        case .skipForward: return arg.isEmpty ? .media(.skip(10)) : nil
        case .skipBack: return arg.isEmpty ? .media(.skip(-10)) : nil
        case .settings: return .settings
        }
    }

    // "vol [app] verb [rest]": the app name is every word before the first verb (set, m, out, or
    // direction keys), so names with spaces work: "vol google chrome set 30".
    static func volumeParts(_ arg: String, _ defs: [CommandDef], _ keys: String = "") -> (app: String?, verb: String, rest: String)? {
        let words = arg.split(separator: " ").map(String.init)
        guard let i = words.firstIndex(where: { ["set", "m", "out"].contains($0) || volumeSteps($0, defs, keys) != nil }) else { return nil }
        return (i == 0 ? nil : words[..<i].joined(separator: " "), words[i], words[(i + 1)...].joined(separator: " "))
    }

    // -1 per quieter key, +1 per louder one, summed. nil if empty or anything else is typed.
    // keys: the two set in Settings, else the window's down and up keys; ↓ and ↑ always work.
    // "all": left and down lower it, up and right raise it.
    static func volumeSteps(_ arg: String, _ defs: [CommandDef], _ keys: String = "") -> Int? {
        if keys == "all" { return directionSteps(arg, defs).map { Int($0.width - $0.height) } }
        let own = Array(keys)
        let steps = arg.map { ch -> Int? in
            if own.count == 2, arrowAction(String(ch)) == nil { return own.firstIndex(of: ch).map { $0 == 0 ? -1 : 1 } }
            switch direction(String(ch), in: defs) {
            case .top: return 1
            case .bottom: return -1
            default: return nil
            }
        }
        guard !steps.isEmpty, !steps.contains(nil) else { return nil }
        return steps.compactMap { $0 }.reduce(0, +)
    }

    // Each direction key is one step, summed: "ll" = two right, "lj" = one right and one down.
    // nil if empty or anything but a direction is typed.
    static func directionSteps(_ arg: String, _ defs: [CommandDef]) -> CGSize? {
        let steps: [Action: CGSize] = [.right: CGSize(width: 1, height: 0), .left: CGSize(width: -1, height: 0),
                                       .bottom: CGSize(width: 0, height: 1), .top: CGSize(width: 0, height: -1)]
        let moves = arg.map { direction(String($0), in: defs).flatMap { steps[$0] } }
        guard !moves.isEmpty, !moves.contains(nil) else { return nil }
        return moves.compactMap { $0 }.reduce(.zero) { CGSize(width: $0.width + $1.width, height: $0.height + $1.height) }
    }

    static func layoutRect(_ a: Action) -> CGRect? {
        switch a {
        case .left: CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .top: CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottom: CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .full: CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center: CGRect(x: 0.15, y: 0.1, width: 0.7, height: 0.8)
        case .leftThird: CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1)
        case .centerThird: CGRect(x: 1.0 / 3, y: 0, width: 1.0 / 3, height: 1)
        case .rightThird: CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1)
        case .leftTwoThirds: CGRect(x: 0, y: 0, width: 2.0 / 3, height: 1)
        case .rightTwoThirds: CGRect(x: 1.0 / 3, y: 0, width: 2.0 / 3, height: 1)
        case .topLeft: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        default: nil
        }
    }

    // The areas left beside a half (the other half), a third (the other two, the far edge first)
    // or a quarter (the other three, beside it first, then below or above, then across);
    // [] for center and full.
    static func fillAreas(_ f: CGRect) -> [CGRect] {
        let near = { (a: CGFloat, b: CGFloat) in abs(a - b) < 0.001 }
        if near(f.width, 0.5), near(f.height, 0.5) {
            let x = 0.5 - f.minX, y = 0.5 - f.minY // the other column and row
            return [CGRect(x: x, y: f.minY, width: 0.5, height: 0.5), CGRect(x: f.minX, y: y, width: 0.5, height: 0.5),
                    CGRect(x: x, y: y, width: 0.5, height: 0.5)]
        }
        if near(f.height, 1), near(f.width, 1.0 / 3) {
            let thirds = [0.0, 1.0 / 3, 2.0 / 3].map { CGRect(x: $0, y: 0, width: 1.0 / 3, height: 1) }
            return (near(f.minX, 2.0 / 3) ? thirds : thirds.reversed()).filter { !near($0.minX, f.minX) }
        }
        if near(f.height, 1), f.width < 0.99 {
            if near(f.minX, 0) { return [CGRect(x: f.maxX, y: 0, width: 1 - f.maxX, height: 1)] }
            if near(f.maxX, 1) { return [CGRect(x: 0, y: 0, width: f.minX, height: 1)] }
        }
        if near(f.width, 1), f.height < 0.99 {
            if near(f.minY, 0) { return [CGRect(x: 0, y: f.maxY, width: 1, height: 1 - f.maxY)] }
            if near(f.maxY, 1) { return [CGRect(x: 0, y: 0, width: 1, height: f.minY)] }
        }
        return []
    }

    // Layouts with a name in the fill picker.
    static let fillNames: [(rect: CGRect, title: String)] = [
        (Action.left, "Left Half"), (.right, "Right Half"), (.top, "Top Half"), (.bottom, "Bottom Half"),
        (.leftThird, "Left Third"), (.centerThird, "Center Third"), (.rightThird, "Right Third"),
        (.leftTwoThirds, "Left Two Thirds"), (.rightTwoThirds, "Right Two Thirds"),
        (.topLeft, "Top Left Quarter"), (.topRight, "Top Right Quarter"),
        (.bottomLeft, "Bottom Left Quarter"), (.bottomRight, "Bottom Right Quarter"),
    ].map { (layoutRect($0.0)!, $0.1) }

    // What the fill picker is headed: "Fill Right Half"; the odd space "re" leaves has no name.
    static func fillTitle(_ f: CGRect) -> String {
        let near = { (a: CGFloat, b: CGFloat) in abs(a - b) < 0.001 }
        let name = fillNames.first { near($0.rect.minX, f.minX) && near($0.rect.minY, f.minY)
            && near($0.rect.width, f.width) && near($0.rect.height, f.height) }?.title
        return "Fill " + (name ?? "Remaining Space")
    }

    // Puts a window somewhere, which takes a moment; the fill picker, and after Shift+Enter the
    // bar, wait for it to land.
    var placesWindow: Bool {
        switch self {
        case .layout, .tabToWindow, .resizeEdge, .moveToDesktop: true
        default: false
        }
    }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    // macOS keeps windows below the menu bar; the Dynamic Island has to reach the top edge.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 780),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let palette = Palette()
    let preview = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let glowPanel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    var hotKey: EventHotKeyRef?
    var subs = Set<AnyCancellable>()
    var target: NSRunningApplication?
    static let runNotification = Notification.Name("com.normalcy.run")
    var statusItem: NSStatusItem?
    // Standard macOS settings window: tabs as toolbar icons, window resizes to each tab.
    lazy var settingsWindow: NSWindow = {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        let pages: [(String, String, AnyView, CGFloat)] = [
            ("General", "gearshape", AnyView(GeneralSettings()), 620),
            ("Commands", "command", AnyView(CommandSettings()), 680),
            ("Windows", "macwindow", AnyView(WindowSettings()), 680),
            ("App Shortcuts", "keyboard.badge.ellipsis", AnyView(AppShortcutSettings()), 520),
            ("Keys", "keyboard", AnyView(KeySettings()), 450),
        ]
        for (title, icon, view, height) in pages {
            let vc = NSHostingController(rootView: view)
            vc.sizingOptions = []
            vc.preferredContentSize = NSSize(width: 560, height: height) // the window resizes to this per tab
            vc.title = title // shown as the window title, like Safari's Settings
            let item = NSTabViewItem(viewController: vc)
            item.label = title
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        let w = NSWindow(contentViewController: tabs)
        w.toolbarStyle = .preference
        // A plain bar in the window's color: the default one shows the page scrolling behind it.
        w.titlebarAppearsTransparent = true
        // That drops the line under the tabs; draw it back.
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        tabs.view.addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: tabs.view.safeAreaLayoutGuide.topAnchor),
            line.leadingAnchor.constraint(equalTo: tabs.view.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: tabs.view.trailingAnchor),
        ])
        w.styleMask.remove(.resizable)
        w.isReleasedWhenClosed = false
        // Opens on the desktop you're on, instead of switching back to the one it was last on.
        w.collectionBehavior = .moveToActiveSpace
        // Back out of Cmd+Tab and the Dock once Settings closes; openSettings puts it in.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            NSApp.setActivationPolicy(.accessory)
        }
        return w
    }()

    static let devIcon: NSImage? = Bundle.main.bundlePath.hasSuffix(".app") ? nil
        : Bundle.module.url(forResource: "AppIcon", withExtension: "png").flatMap(NSImage.init(contentsOf:))

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        // The icon macOS shows for Normalcy, e.g. in alerts and app switchers. Normalcy.app carries
        // its own (scripts/build-app.sh); Bundle.module is only for swift run, and crashes in an .app.
        if let icon = Self.devIcon { NSApp.applicationIconImage = icon }
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        buildPanel()
        registerHotKey()
        Updater.shared.start()
        trackRecentApps()
        // `Normalcy --run "t h"` from a script or terminal runs a command in this instance,
        // against the frontmost app, as if typed in the bar.
        DistributedNotificationCenter.default().addObserver(forName: Self.runNotification, object: nil, queue: .main) {
            [weak self] note in
            guard let text = note.object as? String, let self else { return }
            self.target = NSWorkspace.shared.frontmostApplication
            self.palette.submit(text)
        }
        buildStatusItem()
        CGRequestScreenCaptureAccess() // for desktop thumbnails
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Let the switch animation finish before capturing.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.snapshotDesktop() }
            // Shift+Enter desktop switch: take focus back after the new desktop's app has taken it,
            // or the bar loses focus right after and hides. Each further switch pushes this back.
            if self?.continuing == true { self?.scheduleRefocus(after: 0.3) }
        }
        snapshotDesktop()
    }

    // Only shown while Settings is open, but its shortcuts always work: Cmd+W closes Settings,
    // and Cmd+C / V and the like edit the text in the bar and in Settings.
    static func mainMenu() -> NSMenu {
        let main = NSMenu()
        // macOS shows the bar while Settings is open, and takes the first menu as the app's own.
        let menus: [(String, [(String, Selector, String)])] = [
            ("", []),
            ("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), // capital: with Shift
             ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
             ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")]),
            ("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")]),
        ]
        for (title, items) in menus {
            let menu = NSMenu(title: title), item = NSMenuItem()
            for (title, action, key) in items { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }

    var thumbWindows: [Int: Set<CGWindowID>] = [:] // space ID -> windows its thumbnail shows
    var axCache: [pid_t: (at: Date, windows: [CGWindowID: AXWindow]?)] = [:] // see axWindows(of:)
    // Windows last seen actually showing. Apps keep closed windows around, and from another desktop
    // they can't be told from open ones, so only windows seen on screen get drawn into thumbnails.
    var seen = Set<CGWindowID>()

    // The current desktop is captured as it looks. Others can't be, so any whose windows changed
    // since their thumbnail (or that have none yet) get one rebuilt from their windows.
    func snapshotDesktop() {
        let desks = Desktops.read()
        let settings = settingsWindow.isVisible ? [CGWindowID(settingsWindow.windowNumber)] : []
        let all = Snapshot.windowsBySpace(also: Set(settings))
        // Each display shows a desktop of its own, so windows on any of them are seen.
        for id in Desktops.readAll().compactMap(\.currentID) {
            for w in all[id] ?? [] { if w.onScreen { seen.insert(w.id) } else { seen.remove(w.id) } }
        }
        let windows = all.mapValues { $0.filter { seen.contains($0.id) } }
        Task { @MainActor in
            if let id = desks.currentID, let img = await Snapshot.capture(excluding: [panel, preview, glowPanel]) {
                palette.thumbs[id] = img
                // Wallpaper as it really renders; the file on disk isn't always readable.
                if let bare = await Snapshot.capture(excluding: [panel, preview, glowPanel], bare: true) { palette.wallpaper = bare }
                thumbWindows[id] = Set(windows[id, default: []].map(\.id))
            }
            for id in desks.ids where id != desks.currentID {
                let ws = windows[id, default: []], ids = Set(ws.map(\.id))
                guard thumbWindows[id] != ids, let img = await Snapshot.compose(ws, wallpaper: palette.wallpaper) else { continue }
                palette.thumbs[id] = img
                thumbWindows[id] = ids
            }
        }
    }

    var wallpaperKey: String?
    func loadWallpaper() {
        let url = NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let key = "\(url?.path ?? "")|\(dark)" // reload when the wallpaper or appearance changes
        guard key != wallpaperKey else { return }
        wallpaperKey = key
        palette.wallpaper = url.flatMap { Wallpaper.load($0, dark: dark) }
    }

    func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "command", accessibilityDescription: "Normalcy")
        let menu = NSMenu()
        menu.addItem(withTitle: "Normalcy \(Updater.current ?? "development build")", action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        // Shown only while a newer version is out; nothing installs until it's clicked.
        let update = menu.addItem(withTitle: "", action: #selector(installUpdate), keyEquivalent: "")
        update.target = self
        update.isHidden = true
        Updater.shared.$latest.sink { update.title = "Install Version \($0?.version ?? "")…"; update.isHidden = $0 == nil }.store(in: &subs)
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Normalcy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    // Settings shows how the install is going, and any error.
    @objc func installUpdate() {
        openSettings()
        Updater.shared.install()
    }

    @objc func openSettings() {
        let w = settingsWindow
        // Still open on another desktop, it would take you there; close it so it opens on this one.
        if w.isVisible && !w.isOnActiveSpace { w.orderOut(nil) }
        // Center on the screen you're working on, not the one it was last on.
        if let s = NSScreen.main, w.screen != s { w.setFrameOrigin(NSPoint(x: s.visibleFrame.midX, y: s.visibleFrame.midY)) }
        w.center()
        // A regular app while Settings is open, so Cmd+Tab (and the Dock) can bring it back.
        NSApp.setActivationPolicy(.regular)
        if let icon = Self.devIcon { NSApp.applicationIconImage = icon } // swift run: the Dock tile starts blank
        // The plain activate() is only a request, and macOS can turn it down once the bar has
        // hidden, leaving Settings behind the app in front.
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }

    func buildPanel() {
        palette.submit = { [weak self] text in
            guard let self else { return }
            let cmd = palette.parse(text)
            let fromBar = panel.isVisible // not `--run` from a script
            hide()
            guard let cmd else { return NSSound.beep() }
            let round = fillRound
            // Once the window has landed: offer this desktop's other windows for the space left over.
            run(cmd) { placed in if fromBar { self.fillAfter(cmd, placed: placed, round: round) } }
        }
        palette.submitContinuing = { [weak self] text in
            guard let self, let cmd = palette.parse(text) else { return NSSound.beep() }
            // Scrolling and pointing go in small steps, so keep "s " / "mo " ready; the rest starts blank.
            let stepping = switch cmd { case .scroll, .click: true; default: false }
            let again = stepping ? (text.split(separator: " ").first.map(String.init) ?? "") + " " : ""
            // The bar stays up. Commands that activate an app take focus from it, so it
            // ignores losing focus until it takes it back once the command has landed.
            continuing = true
            palette.text = again
            fillRound += 1 // a fill still waiting from the last Shift+Enter is dropped
            let round = fillRound
            // A command that places a window: taking focus back mid-way would stop it short, so the
            // bar waits until it has landed, and then offers the space left or takes focus back.
            landing = cmd.placesWindow
            run(cmd) { placed in self.fillAfter(cmd, placed: placed, round: round, keepBar: true) }
            if cmd.placesWindow { return }
            // shortcut: fixed delays, not completion callbacks; lengthen if focus comes back too early.
            // Desktop switches come back once the switch lands (see the space-change observer);
            // their delay is only the fallback for when no switch happens, like "d l" on the last desktop.
            let wait: Double = switch cmd {
            case .ctrlKey: 1.5
            case .open: 0.6
            case .switchTab, .history: 0.35
            case .keys, .pressKeys: 0.6 // after pressAndConfirm's keys, up to 4 of them
            default: 0.2
            }
            scheduleRefocus(after: wait)
        }
        palette.cancel = { [weak self] in
            guard let self else { return }
            // Esc in a fill picker started by Shift+Enter: skip the rest, back to the empty bar.
            if palette.fill != nil, fillKeepsBar {
                fillRound += 1
                palette.fill = nil
                placePanel()
                snapshotDesktop()
                refreshWindows()
                return
            }
            hide() // also drops a fill picker still waiting for its window to land
        }
        palette.live = { [weak self] cmd in
            guard let self else { return }
            // Tab mode: the keys go straight to the app, which stays active behind the bar, so the
            // bar keeps focus and keeps taking keys. Activating the app would send the next key to it.
            if case .switchTab(let next) = cmd, let pid = target?.processIdentifier {
                if target == .current { return switchSettingsTab(next) }
                return pressKey(next ? 30 : 33, [.maskCommand, .maskShift], to: pid)
            }
            // ar / se in front of our own Settings would send the keys to the bar itself, and each
            // arrow would type another: the bar holds our keyboard, so there's nothing to do.
            if target == .current, cmd.isLiveKeys { return NSSound.beep() }
            if case .arrow(let dir) = cmd, let pid = target?.processIdentifier {
                return pressKey(Self.arrowKeyCode(dir), Self.arrowFlags, to: pid)
            }
            if case .pressKeys(let keys) = cmd, let pid = target?.processIdentifier {
                return keys.forEach { self.pressKey($0.key, $0.flags, to: pid) }
            }
            // d + left / right: the bar stays up for the next press, like Shift+Enter, and takes
            // focus back once the switch lands.
            if case .ctrlKey = cmd {
                continuing = true
                run(cmd)
                return scheduleRefocus(after: 1.5)
            }
            run(cmd)
        }
        // The front app's own shortcuts come first, so they win a trigger shared with a built-in.
        palette.defs = { [weak self] in Store.shared.defs(for: self?.target?.bundleIdentifier) }
        palette.loadHints = { [weak self] in self?.clickableFrames() ?? [] }
        // Next pass: the bar clears its text on hide, and the label was typed inside that text's didSet.
        palette.clickHint = { [weak self] cmd in DispatchQueue.main.async { self?.hide(); self?.run(cmd) } }
        // Labels go above the bar, so it doesn't hide the ones under it.
        palette.$hints.sink { [weak self] hints in
            guard let self, panel.isVisible else { return }
            preview.order(hints.isEmpty ? .below : .above, relativeTo: panel.windowNumber)
        }.store(in: &subs)
        palette.loadShots = { [weak self] ids in
            guard let self else { return }
            let new = ids.filter { self.shotsAsked.insert($0).inserted }
            // Sharper in the fill picker: the highlighted one is also drawn over the space to fill.
            let round = palette.shotRound, width = palette.fill == nil ? 360 : 960
            Task { @MainActor in
                // One taken before the bar last opened may show the window as it was.
                await Snapshot.windows(new, width: width) { if self.palette.shotRound == round { self.palette.windowShots[$0] = $1 } }
            }
        }
        palette.pickWindow = { [weak self] w, keepBar in
            guard let self else { return }
            let fill = palette.fill
            if keepBar, fill == nil {
                palette.text = ""
                fillRound += 1 // as in submitContinuing
                return focus(w, keepBar: true)
            }
            hide()
            guard let fill else { return focus(w) }
            fillKeepsBar = keepBar // the last pick decides whether the empty bar comes back
            let round = fillRound
            // Closed since the list was made: the area is still empty, so offer it again.
            guard let ax = axWindow(w.pid, id: w.id) else { NSSound.beep(); return offerFill(round) }
            filled(fill, with: w.id)
            focus(w)
            // Once it's in front, macOS's own tiling can place it, with its margins and tile memory.
            poll(10, { self.isFront(ax, pid: w.pid) }) { front in
                if front { self.target = NSRunningApplication(processIdentifier: w.pid) }
                // Quarters: on to the next empty one.
                self.tile(fill, ax, on: self.fillScreen) { _ in self.offerFill(round) }
            }
        }
        panel.contentView = NSHostingView(rootView: PaletteView(model: palette))
        preview.contentView = NSHostingView(rootView: LayoutPreview(model: palette))
        preview.isOpaque = false
        preview.backgroundColor = .clear
        preview.hasShadow = false
        preview.ignoresMouseEvents = true
        // Panels fade out by default. A fading bar gets caught in the desktop-switch animation
        // and reappears on the new desktop, so hide both instantly.
        panel.animationBehavior = .none
        preview.animationBehavior = .none
        preview.level = .floating
        preview.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // Glow style's light: the full width of the screen, so it gets its own click-through panel.
        glowPanel.contentView = NSHostingView(rootView: EdgeGlow(model: palette))
        glowPanel.isOpaque = false
        glowPanel.backgroundColor = .clear
        glowPanel.hasShadow = false
        glowPanel.ignoresMouseEvents = true
        glowPanel.animationBehavior = .none
        glowPanel.level = .statusBar
        glowPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // SwiftUI draws its own; the window shadow would outline the empty area
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
    }

    // The shortcut from Settings (Option+Space by default), re-registered whenever it changes.
    // Carbon hotkeys need no Accessibility permission.
    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ctx in
            Unmanaged<App>.fromOpaque(ctx!).takeUnretainedValue().show()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        let store = Store.shared
        store.$hotKey.combineLatest(store.$recorder).sink { [weak self] key, recorder in
            guard let self else { return }
            if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
            if recorder != nil { return }
            let status = RegisterEventHotKey(key.keyCode, key.modifiers, EventHotKeyID(signature: OSType(0x4E524D4C), id: 1),
                                             GetApplicationEventTarget(), 0, &hotKey)
            store.hotKeyTaken = status != noErr
        }.store(in: &subs)
    }

    // fill: open as the fill picker for that area, offering only `here`. It skips what only the
    // full bar needs (the disk scan for apps, outputs, every desktop's windows), so it opens fast.
    func show(fill area: CGRect? = nil, offering here: [WindowItem] = []) {
        endContinuing()
        fillRound += 1 // the bar opened since: a fill picker still waiting is dropped
        target = NSWorkspace.shared.frontmostApplication
        // Chrome and Electron apps build their accessibility tree only when asked; ask now,
        // so it's ready by the time "cl " needs it.
        if let pid = target?.processIdentifier {
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        captureWindow()
        palette.apps = runningApps()
        palette.text = ""
        palette.desktops = Desktops.read(on: targetScreen)
        loadWallpaper()
        if let area {
            palette.windows = here
            palette.previousWindow = here.first?.id
            palette.fill = area
            palette.selected = palette.initialSelection
        } else {
            palette.fill = nil
            palette.outputs = Self.outputItems()
            palette.installed = Self.installedApps()
            snapshotDesktop()
            refreshWindows()
        }
        palette.windowShots = [:]
        palette.shotRound += 1
        shotsAsked = []
        placePanel()
        panel.makeKeyAndOrderFront(nil)
        if Store.shared.style == .glow { glowPanel.order(.below, relativeTo: panel.windowNumber) }
        DispatchQueue.main.async {
            // A pass later, so it has redrawn without the last command's box; below the bar.
            self.preview.order(.below, relativeTo: self.panel.windowNumber)
            self.palette.focusToken += 1
            withAnimation(.uiEaseOut(0.15)) { self.palette.visible = true }
        }
    }

    // After snapshotDesktop, which updates `seen`.
    func refreshWindows() {
        palette.windows = windowItems(palette.desktops)
        palette.previousWindow = previousWindow(in: palette.windows)
        if palette.windowMatches != nil { palette.selected = palette.initialSelection } // "t " typed already: the list moved under it
    }

    // A screen-tall column; the view places its content inside by style and position.
    func placePanel() {
        // The fill picker sits in the space to fill, so the windows offered show where they'll go.
        if let area = palette.fill, let screen = fillScreen ?? NSScreen.main {
            let v = screen.visibleFrame
            preview.setFrame(v, display: false)
            panel.level = .floating
            panel.setFrame(Self.fillPanel(NSRect(x: v.minX + v.width * area.minX, y: v.maxY - v.height * area.maxY,
                                                 width: v.width * area.width, height: v.height * area.height), in: v), display: false)
            glowPanel.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: 220), display: false)
            return
        }
        if let screen = NSScreen.main {
            let v = screen.visibleFrame
            // Dynamic Island hangs from the very top, over the menu bar, so the column reaches it.
            // Glow lights the very bottom edge, so its column reaches down over the Dock.
            let island = Store.shared.style == .island, glow = Store.shared.style == .glow
            panel.level = island || glow ? .statusBar : .floating
            let bottom = glow ? screen.frame.minY : v.minY, top = island ? screen.frame.maxY : v.maxY
            panel.setFrame(NSRect(x: v.midX - 300, y: bottom, width: 600, height: top - bottom), display: false)
            preview.setFrame(targetScreen?.visibleFrame ?? v, display: false) // same area window commands fill
            glowPanel.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: 220), display: false)
        }
    }

    // Runs `then` once the window has stopped moving. macOS animates tiling, and the bar taking
    // focus mid-way stops the window short of its place. Gives up after about 1.5 s.
    func whenSettled(_ w: AXUIElement?, last: CGRect? = nil, tries: Int = 26, then: @escaping () -> Void) {
        // The first look waits 0.2 s, so a move that starts late isn't taken for one already done.
        DispatchQueue.main.asyncAfter(deadline: .now() + (last == nil ? 0.2 : 0.05)) {
            let now = w.flatMap(self.axFrame)
            if now == nil || (last != nil && now == last) || tries == 0 { return then() }
            self.whenSettled(w, last: now, tries: tries - 1, then: then)
        }
    }

    // Looks every 0.05 s until it's ready, `tries` times at most, then says whether it was.
    func poll(_ tries: Int, _ ready: @escaping () -> Bool, then: @escaping (Bool) -> Void) {
        if ready() { return then(true) }
        guard tries > 0 else { return then(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.poll(tries - 1, ready, then: then) }
    }

    var fillRound = 0 // bumped each time the bar opens
    var fillAreas: [CGRect] = [] // after a window was placed: the areas a picked window can go to
    var fillTaken = Set<CGWindowID>() // windows already placed in this round, left out of the list
    var fillKeepsBar = false // started by Shift+Enter: once nothing is left to fill, the empty bar comes back
    var fillScreen: NSScreen? // the one the first window was placed on; picked windows join it there

    // Closing stays instant: a fading bar would get caught in a desktop switch.
    func hide() {
        endContinuing()
        fillRound += 1 // a fill picker still waiting from an earlier command is dropped
        panel.orderOut(nil)
        preview.orderOut(nil)
        glowPanel.orderOut(nil)
        // Drop the last command's preview box now, unanimated, so it never shows on the next open.
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { palette.text = ""; palette.fill = nil }
        palette.visible = false
    }

    var continuing = false // Shift+Enter ran a command; keep the bar while it runs
    func windowDidResignKey(_ n: Notification) { if !continuing { hide() } }

    // The bar closed or opened afresh: a refocus still waiting from Shift+Enter must not touch it.
    func endContinuing() {
        pendingRefocus?.cancel()
        pendingFocus?.cancel()
        pendingFocus = nil
        continuing = false
        landing = false
        steppedAside = false
    }

    // Back to typing after a Shift+Enter command, against whatever app is now in front.
    // .app bundles in the Applications folders and one folder down (Utilities and the like).
    static func installedApps() -> [AppItem] {
        let fm = FileManager.default
        let roots = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
        var paths: [String] = []
        for root in roots {
            for entry in (try? fm.contentsOfDirectory(atPath: root)) ?? [] where !entry.hasPrefix(".") {
                let path = root + "/" + entry
                if entry.hasSuffix(".app") { paths.append(path); continue }
                for sub in (try? fm.contentsOfDirectory(atPath: path)) ?? [] where sub.hasSuffix(".app") {
                    paths.append(path + "/" + sub)
                }
            }
        }
        var seen = Set<String>()
        return paths
            .map { AppItem(name: fm.displayName(atPath: $0).replacingOccurrences(of: ".app", with: "").plain, path: $0) }
            .filter { seen.insert($0.name).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // Spotlight: files (or folders) whose name has the text, last used first, up to 30.
    static var fileSearch: (query: NSMetadataQuery, observer: NSObjectProtocol)?
    static func stopFileSearch() {
        guard let s = fileSearch else { return }
        s.query.stop()
        NotificationCenter.default.removeObserver(s.observer)
        fileSearch = nil
    }

    static func searchFiles(_ name: String, folders: Bool, done: @escaping ([AppItem]) -> Void) {
        stopFileSearch()
        let q = NSMetadataQuery()
        let kind = folders ? "kMDItemContentType == 'public.folder'" : "kMDItemContentType != 'public.folder'"
        q.predicate = NSPredicate(format: "kMDItemFSName LIKE[cd] %@ AND " + kind, "*\(name)*")
        q.searchScopes = [NSMetadataQueryLocalComputerScope]
        q.sortDescriptors = [NSSortDescriptor(key: "kMDItemLastUsedDate", ascending: false)]
        let observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { _ in
            stopFileSearch()
            let home = NSHomeDirectory()
            // Inside hidden folders and node_modules: thousands of files nobody opens by name.
            let paths = (0..<q.resultCount).lazy
                .compactMap { (q.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String }
                .filter { !$0.contains("/.") && !$0.contains("/node_modules/") }
            done(paths.prefix(30).map { path in
                let dir = (path as NSString).deletingLastPathComponent
                return AppItem(name: (path as NSString).lastPathComponent, path: path,
                               detail: dir.hasPrefix(home) ? "~" + dir.dropFirst(home.count) : dir)
            })
        }
        fileSearch = (q, observer)
        q.start()
    }

    // Every running app with a Dock icon, for "vol": one playing sound may be hidden, minimized or on
    // another desktop. Most recently used first, then the rest by name.
    func runningApps() -> [AppItem] {
        let rank = { (pid: pid_t) in self.recentApps.firstIndex(of: pid) ?? Int.max }
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != NSRunningApplication.current }
            .map { AppItem(name: ($0.localizedName ?? "").plain, icon: $0.icon, pid: $0.processIdentifier) }
            .sorted { (rank($0.pid), $0.name.lowercased()) < (rank($1.pid), $1.name.lowercased()) }
    }

    // Every window for "b ", under its desktop in order, then full-screen apps. Front to back
    // within a desktop. Windows on other desktops are listed
    // only once seen on screen, since apps' kept-around closed windows look just like them.
    func windowItems(_ desks: Desktops) -> [WindowItem] {
        let all = Snapshot.windowsBySpace()
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != .current }
        let byPid = Dictionary(apps.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [WindowItem] = [], taken = Set<CGWindowID>()
        // Accessibility sees only the desktop on screen. It tells real windows from popovers and the
        // like, and knows their titles without Screen Recording.
        let here = desks.currentID.flatMap { all[$0] } ?? []
        let known = axWindows(of: Set(here.filter(\.onScreen).map(\.pid)).intersection(byPid.keys))
        // A window on all desktops lists once, under the current one, so picking it stays here.
        let hereIDs = Set(here.filter(\.onScreen).map(\.id))
        // With "Displays have separate Spaces" on, the other displays' desktops are named for their display.
        let others = Desktops.readAll().filter { $0.ids != desks.ids }
        let otherName = { (space: Int) -> String? in
            for (d, other) in others.enumerated() {
                if let n = other.ids.firstIndex(of: space) { return "Display \(d + 2) · Desktop \(n + 1)" }
            }
            return nil
        }
        let rest = all.keys.filter { !desks.ids.contains($0) }.sorted { (otherName($0) == nil ? 1 : 0, $0) < (otherName($1) == nil ? 1 : 0, $1) }
        for space in desks.ids + rest {
            let n = desks.ids.firstIndex(of: space)
            let group = n.map { "Desktop \($0 + 1)" + (space == desks.currentID ? " · Current" : "") } ?? otherName(space) ?? "Full Screen"
            for w in all[space, default: []] where space == desks.currentID ? w.onScreen : seen.contains(w.id) && !hereIDs.contains(w.id) {
                guard let app = byPid[w.pid] else { continue }
                let ax = space == desks.currentID ? known[w.pid] : nil
                guard Self.isListed(w.id, w.frame.size, in: ax), taken.insert(w.id).inserted else { continue }
                out.append(WindowItem(id: w.id, pid: w.pid, app: (app.localizedName ?? "").plain, title: w.title.isEmpty ? ax?[w.id]?.title ?? "" : w.title,
                                      icon: app.icon, space: space, group: group))
            }
        }
        return out
    }

    // The window used before the one in front: the second one on this desktop, front to back,
    // else the front window of the app used before (on another desktop, say).
    // shortcut: stacking order stands in for when windows were used; track window focus if it guesses wrong.
    func previousWindow(in list: [WindowItem]) -> CGWindowID? {
        let here = list.filter { $0.id != 0 && $0.space == palette.desktops.currentID }
        if here.count > 1 { return here[1].id }
        let pid = recentApps.first { $0 != target?.processIdentifier && $0 != NSRunningApplication.current.processIdentifier }
        return list.first { $0.id != 0 && $0.pid == pid }?.id
    }

    // "b ": brings that window forward, going to its desktop first when it's on another.
    // keepBar (Shift+Return): the bar stays up and takes focus back once the window has it.
    func focus(_ w: WindowItem, keepBar: Bool = false) {
        guard let app = NSRunningApplication(processIdentifier: w.pid) else { return NSSound.beep() }
        if keepBar {
            endContinuing() // whatever the last Shift+Return still had waiting
            continuing = true
        }
        let raise = { [weak self] in
            if keepBar { self?.pendingFocus = nil }
            if let ax = self?.axWindow(w.pid, id: w.id) {
                AXUIElementSetAttributeValue(ax, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
            }
            app.unhide()
            app.activate()
            // A full-screen app's space slides in first; the space-change observer cuts that wait short.
            if keepBar { self?.scheduleRefocus(after: w.group == "Full Screen" ? 1.5 : 0.3) }
        }
        let desks = Desktops.read(on: targetScreen)
        // Another app's windows are reachable through Accessibility only on the desktop on screen.
        if w.space != desks.currentID, let n = desks.ids.firstIndex(of: w.space), n < Command.digitKeys.count {
            let steps = desktopKeys(Command.digitKeys[n]).count
            let item = DispatchWorkItem(block: raise)
            if keepBar { pendingFocus = item } // closing the bar cancels it
            run(.ctrlKey(Command.digitKeys[n]))
            // shortcut: fixed wait for the switch to land; lengthen if the window doesn't come forward.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 + Self.switchGap * Double(max(steps - 1, 0)), execute: item)
        } else {
            raise() // full screen, or past desktop 9: activating the app takes macOS to one of its windows
        }
    }

    func axWindow(_ pid: pid_t, id: CGWindowID) -> AXUIElement? {
        let ax: [AXUIElement] = axAttr(AXUIElementCreateApplication(pid), kAXWindowsAttribute) ?? []
        return ax.first { Self.windowID($0) == id }
    }

    static func windowID(_ w: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(w, &id) == .success ? id : nil
    }

    var recentApps: [pid_t] = [] // pids by last activation, newest first, since Normalcy started
    func trackRecentApps() {
        if let front = NSWorkspace.shared.frontmostApplication { recentApps = [front.processIdentifier] }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            recentApps.removeAll { $0 == app.processIdentifier }
            recentApps.insert(app.processIdentifier, at: 0)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                          object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if #available(macOS 14.2, *) { AppRoute.routes.removeValue(forKey: app.processIdentifier)?.stop() }
        }
    }

    // The target window's frame, so resize commands can preview where it will go.
    func captureWindow() {
        palette.window = focusedWindow().flatMap(axFrame)
        targetScreen = Self.screen(of: palette.window)
        palette.screen = Self.bounds(of: targetScreen)
        if let v = targetScreen?.visibleFrame { preview.setFrame(v, display: false) }
    }

    var targetScreen: NSScreen? // the one that window is on, as of captureWindow
    var shotsAsked = Set<CGWindowID>() // windows whose picture was asked for since the bar opened

    var pendingFocus: DispatchWorkItem? // Shift+Return on a window on another desktop: brings it forward once there
    var dragging = false // moveWindow is holding the mouse down

    var landing = false // Shift+Return on a command that places a window: it hasn't landed yet

    var pendingRefocus: DispatchWorkItem?
    // Not while a window is still on its way: that takes focus back itself once it's done.
    func scheduleRefocus(after delay: Double) {
        pendingRefocus?.cancel()
        guard pendingFocus == nil, !dragging, !landing else { return }
        let w = DispatchWorkItem { [weak self] in self?.refocus() }
        pendingRefocus = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    var steppedAside = false // the bar hid for pressAndConfirm's keys and comes back on refocus

    func refocus() {
        pendingRefocus?.cancel()
        continuing = false
        landing = false
        guard panel.isVisible || steppedAside else { return }
        steppedAside = false
        target = NSWorkspace.shared.frontmostApplication
        captureWindow()
        palette.apps = runningApps()
        palette.outputs = Self.outputItems()
        palette.desktops = Desktops.read(on: targetScreen)
        snapshotDesktop() // the command may have changed this desktop
        refreshWindows()
        panel.makeKeyAndOrderFront(nil)
        palette.focusToken += 1
    }

    // landed: called once for each command that places a window, when that window has stopped
    // moving; nil when there was none to place.
    func run(_ cmd: Command, landed: @escaping (AXUIElement?) -> Void = { _ in }) {
        switch cmd {
        case .open(let name):
            _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/open"), arguments: ["-a", name])
        case .openPath(let path):
            NSWorkspace.shared.open(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
        case .focus(let q):
            Self.runningApp(q)?.activate()
        case .focusWindow(let dir):
            focusWindow(dir)
        case .ctrlKey(let key):
            // Let the window server drop the hidden bar before the desktop slides.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.pressCtrl(self.desktopKeys(key))
            }
        case .moveToDesktop(let key):
            moveWindow(toDesktop: key, landed: landed)
        case .layout(let f):
            guard let w = focusedWindow() else { return landed(nil) }
            tile(f, w, on: Self.screen(of: axFrame(w)), landed: landed)
        case .resize:
            resizeFocused(cmd)
        case .resizeEdge:
            // Nothing moved (re hl, or a window at its smallest): nothing was placed either.
            let w = resizeFocused(cmd)
            whenSettled(w) { landed(w.flatMap(self.axFrame) == nil ? nil : w) }
        case .scroll(let steps):
            scroll(steps)
        case .pointerTo(let p):
            postMouse(.mouseMoved, p)
        case .pointerBy(let d):
            let p = CGEvent(source: nil)?.location ?? .zero
            postMouse(.mouseMoved, CGPoint(x: p.x + d.width, y: p.y + d.height))
        case .click(let right, let count):
            click(right: right, count: count)
        case .clickAt(let p, let right, let count):
            postMouse(.mouseMoved, p)
            click(right: right, count: count)
        case .tabToWindow(let layout):
            // The bar took key focus from the app's window. Hand it back first, or Safari
            // applies the command to a different tab than the one showing.
            target?.activate()
            let origin = focusedWindow()
            if let origin { AXUIElementPerformAction(origin, kAXRaiseAction as CFString) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                let before = self.windows()
                guard self.pressMenuItem("Move Tab to New Window") else { NSSound.beep(); return landed(nil) }
                self.waitForNewWindow(before: before) { new in
                    // No new window: no tab moved out (e.g. only one tab), so leave things alone.
                    guard let new else { return landed(nil) }
                    // Safari opens the moved tab as the new window. Apps using standard macOS tabs
                    // keep the moved tab's own window, and the tabs left behind become the new one.
                    // The moved tab's window is the one in front, once focus has stopped moving:
                    // twice in a row, as it can pass over the new one, or get there late.
                    var last = false
                    self.poll(10) {
                        let now = self.frontWindow().map { CFEqual($0, new) } ?? false
                        defer { last = now }
                        return now && last
                    } then: { movedIsNew in
                        let w = movedIsNew ? new : origin ?? new
                        if let layout { self.place(layout, window: w) }
                        self.whenSettled(w) { landed(w) }
                    }
                }
            }
        case .switchTab(let next):
            if target == .current { return switchSettingsTab(next) }
            // Cmd+Shift+] / [: next / previous tab in Safari, Chrome, Firefox, Finder, Terminal and VS Code.
            pressInTarget(next ? 30 : 33, [.maskCommand, .maskShift]) // kVK_ANSI_RightBracket / LeftBracket
        case .arrow(let dir):
            pressInTarget(Self.arrowKeyCode(dir), Self.arrowFlags)
        case .pressKeys(let keys):
            pressAndConfirm(keys)
        case .keys(let k):
            pressAndConfirm([KeyPress(key: CGKeyCode(k.keyCode), flags: k.eventFlags)])
        case .history(let forward):
            // Cmd+] / [: what a two-finger swipe does in Safari, Chrome, Firefox and Finder.
            // There's no public API to post the swipe itself.
            pressInTarget(forward ? 30 : 33, .maskCommand)
        case .volume(let app, let change):
            runVolume(app: app, change)
        case .media(let m):
            Media.send(m)
        case .settings:
            openSettings()
        }
    }

    // kVK_LeftArrow, kVK_DownArrow, kVK_UpArrow, kVK_RightArrow
    static func arrowKeyCode(_ dir: Action) -> CGKeyCode {
        switch dir { case .left: 123; case .bottom: 125; case .top: 126; default: 124 }
    }
    // A real arrow key press carries these; some apps check for them.
    static let arrowFlags: CGEventFlags = [.maskNumericPad, .maskSecondaryFn]

    // Like pressInTarget, for several keys. Cmd+C / X / V among them shows "Copied", "Cut" or
    // "Pasted"; copy and cut only once the clipboard has changed, so with nothing selected, nothing shows.
    func pressAndConfirm(_ keys: [KeyPress]) {
        // After Shift+Return the bar is still up and holds the keyboard, so the app in front gets
        // the keys without its window focused: a page like Google Docs never sees them, and Safari
        // takes Cmd+→ as Forward. Step the bar aside; refocus brings it back.
        if continuing, panel.isVisible { steppedAside = true; panel.orderOut(nil) }
        let before = NSPasteboard.general.changeCount
        let edit = keys.first { $0.flags == .maskCommand && [7, 8, 9].contains($0.key) }?.key // kVK_ANSI_X, C, V
        activateTarget()
        // A gap between keys: browsers apply a selection in the page asynchronously, while Cmd+C
        // goes through the Edit menu at once, so without it the copy beats the selection.
        // shortcut: fixed 80 ms gaps; lengthen if a slow app still copies too early.
        let gap = 0.08, start = 0.15
        for (i, k) in keys.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + start + gap * Double(i)) { self.pressKey(k.key, k.flags) }
        }
        guard let edit else { return }
        // Then a wait for the app to fill the clipboard.
        DispatchQueue.main.asyncAfter(deadline: .now() + start + gap * Double(keys.count) + 0.25) {
            if edit == 9 { self.showToast("Pasted") }
            else if NSPasteboard.general.changeCount != before { self.showToast(edit == 8 ? "Copied" : "Cut") }
        }
    }

    // A short note at the bottom of the screen that fades on its own, like the volume HUD.
    lazy var toast: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return p
    }()
    var toastHide: DispatchWorkItem?

    func showToast(_ text: String) {
        let view = NSHostingView(rootView: Text(text)
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .accessibilityLabel(text))
        toast.contentView = view
        let size = view.fittingSize
        if let v = NSScreen.main?.visibleFrame {
            toast.setFrame(NSRect(x: v.midX - size.width / 2, y: v.minY + 80, width: size.width, height: size.height), display: true)
        }
        toast.alphaValue = 1
        toast.orderFrontRegardless()
        NSAccessibility.post(element: toast, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        toastHide?.cancel()
        let hide = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; self?.toast.animator().alphaValue = 0 },
                                                 completionHandler: { if self?.toast.alphaValue == 0 { self?.toast.orderOut(nil) } })
        }
        toastHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: hide)
    }

    // Our own Settings doesn't take the keyboard back on its own once the bar is gone; hand it over.
    func activateTarget() {
        if target == .current, settingsWindow.isVisible { settingsWindow.makeKeyAndOrderFront(nil) }
        target?.activate()
    }

    // Same as .tabToWindow: give the app back key focus first, then press the keys.
    func pressInTarget(_ key: CGKeyCode, _ flags: CGEventFlags) {
        activateTarget()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.pressKey(key, flags) }
    }

    func pressKey(_ key: CGKeyCode, _ flags: CGEventFlags, to pid: pid_t? = nil) {
        if !AXIsProcessTrusted() { NSSound.beep(); print("Normalcy: grant Accessibility permission"); return }
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down)
            e?.flags = flags
            if let pid { e?.postToPid(pid) } else { e?.post(tap: .cghidEventTap) }
        }
    }

    // macOS drops a desktop switch that comes right on the heels of another, so they're spaced out.
    static let switchGap = 0.15
    func pressCtrl(_ keys: [CGKeyCode]) {
        for (i, key) in keys.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.switchGap * Double(i)) { self.pressCtrl(key) }
        }
    }

    @discardableResult
    func pressCtrl(_ key: CGKeyCode) -> Bool {
        // Needs "Switch to Desktop N" / "Move left/right a space" enabled in
        // System Settings > Keyboard > Keyboard Shortcuts > Mission Control.
        // Without Accessibility trust, posted events are silently dropped.
        if !AXIsProcessTrusted() { NSSound.beep(); print("Normalcy: grant Accessibility permission"); return false }
        // Real arrow key events carry fn + numpad flags; Mission Control ignores them otherwise.
        let flags: CGEventFlags = key == 123 || key == 124
            ? [.maskControl, .maskSecondaryFn, .maskNumericPad] : .maskControl
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
        return true
    }

    // Ctrl+N only works when "Switch to Desktop N" is turned on (off by default).
    // When it's off, step there with Ctrl+Left/Right from the current desktop instead.
    func desktopKeys(_ key: CGKeyCode) -> [CGKeyCode] {
        guard let i = Command.digitKeys.firstIndex(of: key), !Self.shortcutEnabled(118 + i),
              let cur = Desktops.read(on: Self.screen(of: focusedWindow().flatMap(axFrame))).current else { return [key] }
        let n = i + 1
        return Array(repeating: n > cur ? 124 : 123, count: abs(n - cur))
    }

    // Mission Control shortcut IDs: 118 = Switch to Desktop 1, 119 = Desktop 2, ...
    static func shortcutEnabled(_ id: Int) -> Bool {
        let all = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        return (all?["\(id)"] as? [String: Any])?["enabled"] as? Bool ?? false
    }

    // No public API moves a window between spaces. Instead: hold the mouse down on the
    // title bar, switch desktop, release — macOS carries a dragged window along.
    func moveWindow(toDesktop key: CGKeyCode, landed: @escaping (AXUIElement?) -> Void = { _ in }) {
        let keys = desktopKeys(key)
        guard !dragging, AXIsProcessTrusted(), !keys.isEmpty, let w = focusedWindow(), let grab = titleBarPoint(w) else {
            NSSound.beep(); return landed(nil)
        }
        let screen = Self.screen(of: axFrame(w)), from = Desktops.read(on: screen).currentID
        dragging = true
        pendingRefocus?.cancel()
        let restore = CGEvent(source: nil)?.location ?? grab
        postMouse(.mouseMoved, grab)
        postMouse(.leftMouseDown, grab)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.pressCtrl(keys)
            // Wait for the space-switch animation(s) before letting go.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + (0.3 + Self.switchGap) * Double(keys.count - 1)) {
                self.postMouse(.leftMouseUp, grab)
                CGWarpMouseCursorPosition(restore)
                // Runs even if the bar closed meanwhile, so the button never stays down.
                self.dragging = false
                // Landed once the other desktop is the current one; never when there was none that way.
                self.poll(20) { Desktops.read(on: screen).currentID != from } then: { moved in
                    // The drag may not have caught the window: then the desktop changed without it.
                    guard moved, let id = Self.windowID(w), let now = Desktops.read(on: screen).currentID,
                          Desktops.spaces(of: id).contains(now) else { return landed(nil) }
                    self.whenSettled(w) { landed(w) }
                }
            }
        }
    }

    // Clicks where the pointer is. The bar may be under it (Shift+Return keeps it up), so clicks
    // pass through it for a moment.
    func click(right: Bool, count: Int) {
        panel.ignoresMouseEvents = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let p = CGEvent(source: nil)?.location ?? .zero
            let (down, up, button): (CGEventType, CGEventType, CGMouseButton) =
                right ? (.rightMouseDown, .rightMouseUp, .right) : (.leftMouseDown, .leftMouseUp, .left)
            for n in 1...count {
                for type in [down, up] {
                    let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)
                    e?.setIntegerValueField(.mouseEventClickState, value: Int64(n)) // 2 makes it a double-click
                    // A plain click, even with Shift still down from the last key (a capital label, or
                    // Shift+Return): Safari takes Shift+click on a link as "Add to Reading List".
                    e?.flags = []
                    e?.post(tap: .cghidEventTap)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.panel.ignoresMouseEvents = false }
        }
    }

    static let clickableRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXComboBox",
        "AXTextField", "AXTextArea", "AXDisclosureTriangle", "AXRow",
    ]

    // The showing part of each clickable element in the front window, for "cl " labels.
    // An element is skipped when its middle is scrolled out of view; nothing inside it gets its own label.
    // shortcut: stops after 5000 elements and doesn't check for things covering it; raise if big pages miss labels.
    func clickableFrames() -> [CGRect] {
        guard let win = frontWindow(), let wf = axFrame(win) else { return [] }
        let attrs = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute] as CFArray
        var out: [CGRect] = [], budget = 5000
        func walk(_ e: AXUIElement, _ clip: CGRect) {
            guard budget > 0 else { return }
            budget -= 1
            var vals: CFArray?
            // One round trip for all four, instead of four.
            guard AXUIElementCopyMultipleAttributeValues(e, attrs, [], &vals) == .success,
                  let v = vals as? [AnyObject], v.count == 4 else { return }
            let role = v[0] as? String ?? ""
            var origin = CGPoint.zero, size = CGSize.zero
            let hasFrame = CFGetTypeID(v[1]) == AXValueGetTypeID() && CFGetTypeID(v[2]) == AXValueGetTypeID()
                && AXValueGetValue(v[1] as! AXValue, .cgPoint, &origin) && AXValueGetValue(v[2] as! AXValue, .cgSize, &size)
            let f = hasFrame ? CGRect(origin: origin, size: size) : nil
            var clip = clip
            if role == "AXScrollArea" || role == "AXWebArea", let f { clip = clip.intersection(f) }
            if clip.isNull || clip.isEmpty { return }
            if Self.clickableRoles.contains(role) {
                if let f, f.width >= 4, f.height >= 4, clip.contains(CGPoint(x: f.midX, y: f.midY)) {
                    out.append(f.intersection(clip))
                }
                return
            }
            for kid in v[3] as? [AXUIElement] ?? [] { walk(kid, clip) }
        }
        walk(win, wf)
        return out
    }

    func postMouse(_ type: CGEventType, _ p: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    // Where to grab the window: the middle of the widest stretch of its title row with nothing
    // clickable in it. Apps drawing their own title bar (Claude, other Electron apps) put buttons
    // right of the green one; their drag area is the empty part.
    // shortcut: a stretch with nothing clickable is taken as draggable; a web app that marks empty
    // space no-drag won't move. Upgrade: try the next widest stretch if the window didn't follow.
    func titleBarPoint(_ w: AXUIElement) -> CGPoint? {
        guard let wf = axFrame(w) else { return nil }
        let start: CGPoint
        if let zoom = axElement(w, kAXZoomButtonAttribute), let f = axFrame(zoom) {
            start = CGPoint(x: f.maxX + 8, y: f.midY)
        } else {
            start = CGPoint(x: wf.minX + 90, y: wf.minY + 12)
        }
        func clickable(_ e: AXUIElement) -> Bool {
            var role: CFTypeRef?, acts: CFArray?
            AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &role)
            AXUIElementCopyActionNames(e, &acts)
            return Self.clickableRoles.contains(role as? String ?? "") || ((acts as? [String])?.contains("AXPress") ?? false)
        }
        // Safari's toolbar buttons hit-test as the bare window, so also block the frames of
        // clickable things near the top of the window's tree.
        var blocked: [CGRect] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            var kids: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &kids)
            for k in kids as? [AXUIElement] ?? [] {
                guard let f = axFrame(k), f.minY <= start.y, f.maxY >= start.y else { continue }
                if clickable(k) { blocked.append(f) } else if depth < 3 { walk(k, depth + 1) }
            }
        }
        walk(w, 0)
        var pid: pid_t = 0
        AXUIElementGetPid(w, &pid)
        let sys = AXUIElementCreateSystemWide()
        let xs = Array(stride(from: start.x, to: wf.maxX - 8, by: 8))
        let free = xs.map { x -> Bool in
            guard !blocked.contains(where: { $0.minX <= x && x <= $0.maxX }) else { return false }
            var hit: AXUIElement?, elPid: pid_t = 0
            guard AXUIElementCopyElementAtPosition(sys, Float(x), Float(start.y), &hit) == .success, var el = hit,
                  AXUIElementGetPid(el, &elPid) == .success, elPid == pid else { return false }
            // A tab's icon or title isn't clickable itself; the tab around it is.
            for _ in 0..<5 {
                if clickable(el) { return false }
                var parent: CFTypeRef?
                guard AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parent) == .success,
                      let p = parent, CFGetTypeID(p) == AXUIElementGetTypeID() else { break }
                el = p as! AXUIElement
            }
            return true
        }
        return Self.widestRunMiddle(xs, free).map { CGPoint(x: $0, y: start.y) } ?? start
    }

    // Middle x of the longest run of true in free, nil if none.
    static func widestRunMiddle(_ xs: [CGFloat], _ free: [Bool]) -> CGFloat? {
        var best: Range<Int>?, from: Int?
        for i in 0...free.count {
            if i < free.count, free[i] { from = from ?? i; continue }
            if let f = from, (f..<i).count > (best?.count ?? 0) { best = f..<i }
            from = nil
        }
        return best.map { (xs[$0.lowerBound] + xs[$0.upperBound - 1]) / 2 }
    }

    func axFrame(_ e: AXUIElement) -> CGRect? {
        guard let origin = axValue(e, kAXPositionAttribute, .cgPoint, CGPoint.zero),
              let size = axValue(e, kAXSizeAttribute, .cgSize, CGSize.zero) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    // Apps with native macOS tabs (Ghostty, Safari, Finder, Terminal...) list this under the Window menu.
    // Pressing it through Accessibility works no matter which menu or shortcut the app uses.
    // Layouts macOS tiles itself, by their Window menu items. A window macOS tiled remembers that
    // tile and goes back to it after Mission Control, whatever size it was set to since; tiling
    // through macOS keeps what it remembers in step. Thirds and Center have no tile: placed directly.
    // shortcut: English menu titles only; other languages fall back to placing directly.
    static let macTiles: [(CGRect, [String])] = [
        (Action.full, ["Window", "Fill"]),
        (.left, ["Window", "Move & Resize", "Left"]), (.right, ["Window", "Move & Resize", "Right"]),
        (.top, ["Window", "Move & Resize", "Top"]), (.bottom, ["Window", "Move & Resize", "Bottom"]),
        (.topLeft, ["Window", "Move & Resize", "Top Left"]), (.topRight, ["Window", "Move & Resize", "Top Right"]),
        (.bottomLeft, ["Window", "Move & Resize", "Bottom Left"]), (.bottomRight, ["Window", "Move & Resize", "Bottom Right"]),
    ].map { (Command.layoutRect($0.0)!, $0.1) }

    func macTile(_ f: CGRect) -> Bool {
        Self.macTiles.first { $0.0 == f }.map { pressMenuPath($0.1) } ?? false
    }

    // Presses the menu item at that path (menu, submenu…, item), if it's there and enabled.
    func pressMenuPath(_ path: [String]) -> Bool {
        guard let pid = target?.processIdentifier,
              var e: AXUIElement = axAttr(AXUIElementCreateApplication(pid), kAXMenuBarAttribute) else { return false }
        for title in path {
            // An item's one child is its menu, whose children are the items.
            let kids: [AXUIElement] = axAttr(e, kAXChildrenAttribute) ?? []
            let items = kids.flatMap { k in (axAttr(k, kAXRoleAttribute) as String?) == kAXMenuRole ? (axAttr(k, kAXChildrenAttribute) ?? []) : [k] }
            guard let next = items.first(where: { (axAttr($0, kAXTitleAttribute) as String?) == title }) else { return false }
            e = next
        }
        guard (axAttr(e, kAXEnabledAttribute) as Bool?) == true else { return false }
        return AXUIElementPerformAction(e, kAXPressAction as CFString) == .success
    }

    func pressMenuItem(_ title: String) -> Bool {
        guard let pid = target?.processIdentifier else { return false }
        // Menu bar > menu bar item > menu > menu item: 3 levels down.
        func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            if (axAttr(e, kAXTitleAttribute) as String?) == title { return e }
            guard depth < 3, let kids: [AXUIElement] = axAttr(e, kAXChildrenAttribute) else { return nil }
            return kids.lazy.compactMap { find($0, depth + 1) }.first
        }
        guard let bar: AXUIElement = axAttr(AXUIElementCreateApplication(pid), kAXMenuBarAttribute),
              let item = find(bar, 0), (axAttr(item, kAXEnabledAttribute) as Bool?) == true else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    func windows() -> [AXUIElement] {
        guard let app = target else { return [] }
        return axAttr(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) ?? []
    }

    // Polls up to 1 s for a window that wasn't there before; how long it takes varies by app.
    // Not a popover or a status bubble that happens to show up meanwhile.
    func waitForNewWindow(before: [AXUIElement], tries: Int = 20, then: @escaping (AXUIElement?) -> Void) {
        if let w = windows().first(where: { w in !before.contains { CFEqual($0, w) } && isStandard(w) }) { return then(w) }
        guard tries > 0 else { return then(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.waitForNewWindow(before: before, tries: tries - 1, then: then)
        }
    }

    // A window to place or list, not a dialog, floating panel, popover, sheet or status bubble.
    // Some apps don't say what their windows are; then those of a usable size count.
    static func isStandard(role: String?, subrole: String?, size: CGSize) -> Bool {
        guard role == nil || role == kAXWindowRole, size.width > 50, size.height > 50 else { return false }
        if let subrole, subrole != kAXUnknownSubrole { return subrole == kAXStandardWindowSubrole }
        return size.width >= 120 && size.height >= 100
    }

    func isStandard(_ w: AXUIElement) -> Bool {
        Self.isStandard(role: axAttr(w, kAXRoleAttribute), subrole: axAttr(w, kAXSubroleAttribute), size: axFrame(w)?.size ?? .zero)
    }

    typealias AXWindow = (title: String, standard: Bool)

    // Those of several apps, asked side by side: each takes about 20 ms to answer, and the bar
    // waits for it to open. An app missing from the result didn't answer. Answers are kept for
    // half a second, so the fill picker, which asks two or three times as it opens, asks once.
    func axWindows(of pids: Set<pid_t>) -> [pid_t: [CGWindowID: AXWindow]] {
        let now = Date()
        axCache = axCache.filter { now.timeIntervalSince($0.value.at) < 0.5 }
        let ask = Array(pids.filter { axCache[$0] == nil }), lock = NSLock()
        var found: [pid_t: [CGWindowID: AXWindow]?] = [:]
        DispatchQueue.concurrentPerform(iterations: ask.count) { i in
            let windows = self.axWindows(ask[i])
            lock.withLock { found[ask[i]] = windows }
        }
        for (pid, windows) in found { axCache[pid] = (now, windows) }
        return pids.reduce(into: [:]) { out, pid in if let w = axCache[pid]?.windows { out[pid] = w } }
    }

    // What Accessibility knows about an app's windows on this desktop, by window ID; nil when
    // it couldn't ask (no permission) or the app didn't answer in time.
    func axWindows(_ pid: pid_t) -> [CGWindowID: AXWindow]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25) // an app that hangs must not hold up the bar
        guard let windows: [AXUIElement] = axAttr(app, kAXWindowsAttribute) else { return nil }
        var out: [CGWindowID: AXWindow] = [:]
        for w in windows {
            if let id = Self.windowID(w) { out[id] = (axAttr(w, kAXTitleAttribute) ?? "", isStandard(w)) }
        }
        return out
    }

    // Whether a window on screen belongs in the list. Accessibility leaves popovers and the like
    // out of an app's windows, or calls them something else. An app with nothing but a dialog keeps
    // it. When Accessibility couldn't say (no permission, the app didn't answer, or another
    // desktop, which it can't see): nil, and size alone decides. An app it says has no windows
    // has none: what's left on screen is a closed window's leftover.
    static func isListed(_ id: CGWindowID, _ size: CGSize, in ax: [CGWindowID: AXWindow]?) -> Bool {
        let usable = size.width >= 120 && size.height >= 100
        guard let ax else { return usable }
        guard let w = ax[id] else { return false }
        return w.standard || usable && !ax.values.contains { $0.standard }
    }

    // Windows of regular apps showing on this desktop, front to back. Frames are global, top-left origin.
    func visibleWindows() -> [(id: CGWindowID, pid: pid_t, frame: CGRect)] {
        let regular = Set(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != NSRunningApplication.current }.map(\.processIdentifier))
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let shown = info.compactMap { w -> (id: CGWindowID, pid: pid_t, frame: CGRect)? in
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, regular.contains(pid),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let f = CGRect(dictionaryRepresentation: b) else { return nil }
            return (id, pid, f)
        }
        let known = axWindows(of: Set(shown.map(\.pid)))
        return shown.filter { Self.isListed($0.id, $0.frame.size, in: known[$0.pid]) }
    }

    // Switches to the nearest window on this desktop in that direction from the front window.
    func focusWindow(_ dir: Action) {
        let wins = visibleWindows(), front = focusedWindow().flatMap(Self.windowID)
        // The list is front to back, so failing that, the target app's first window is the one in front.
        guard let cur = wins.firstIndex(where: { $0.id == front }) ?? wins.firstIndex(where: { $0.pid == target?.processIdentifier }),
              let i = Self.neighbor(of: wins[cur].frame, in: wins.map(\.frame), toward: dir, skip: cur),
              let app = NSRunningApplication(processIdentifier: wins[i].pid) else { return NSSound.beep() }
        if let w = axWindow(wins[i].pid, id: wins[i].id) {
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        app.activate()
    }

    // Index of the closest frame whose center lies that way from `cur`'s center; sideways
    // distance counts double so the window straight ahead wins over one off to the side.
    static func neighbor(of cur: CGRect, in frames: [CGRect], toward dir: Action, skip: Int) -> Int? {
        let score = { (f: CGRect) -> CGFloat? in
            let dx = f.midX - cur.midX, dy = f.midY - cur.midY
            let (ahead, side): (CGFloat, CGFloat) = switch dir {
            case .left: (-dx, dy)
            case .right: (dx, dy)
            case .top: (-dy, dx)
            default: (dy, dx)
            }
            return ahead > 0 ? ahead + 2 * abs(side) : nil
        }
        return frames.indices.filter { $0 != skip && frames[$0] != cur }
            .compactMap { i in score(frames[i]).map { (i, $0) } }
            .min { $0.1 < $1.1 }?.0
    }

    // The window to place, resize or move: the one in front, or when that's a dialog or a floating
    // panel, the window it belongs to.
    func focusedWindow() -> AXUIElement? {
        let front = frontWindow()
        guard let target, target != .current, !(front.map(isStandard) ?? false) else { return front }
        let main = axElement(AXUIElementCreateApplication(target.processIdentifier), kAXMainWindowAttribute)
        if let main, isStandard(main) { return main }
        return windows().first { isStandard($0) && (axAttr($0, kAXMinimizedAttribute) as Bool?) != true } ?? front
    }

    // The window keys go to, whatever kind it is.
    func frontWindow() -> AXUIElement? {
        guard let app = target else { return nil }
        // In front of our own Settings, the bar is the focused window; Settings is the main one.
        let attr = app == .current ? kAXMainWindowAttribute : kAXFocusedWindowAttribute
        return axElement(AXUIElementCreateApplication(app.processIdentifier), attr)
    }

    // tn / tp / ts in our own Settings: its pages are toolbar tabs, which Cmd+Shift+] doesn't move.
    func switchSettingsTab(_ next: Bool) {
        guard let tabs = settingsWindow.contentViewController as? NSTabViewController else { return }
        let n = tabs.tabViewItems.count
        tabs.selectedTabViewItemIndex = (tabs.selectedTabViewItemIndex + (next ? 1 : -1) + n) % n
    }

    // That window has the keyboard: its app is in front and it's that app's focused window.
    func isFront(_ w: AXUIElement, pid: pid_t) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let focused: AXUIElement = axElement(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute) else { return false }
        return CFEqual(focused, w)
    }

    // On the screen the window is on, unless another is given.
    func place(_ f: CGRect, window w: AXUIElement, on screen: NSScreen? = nil) {
        guard let bounds = Self.bounds(of: screen ?? Self.screen(of: axFrame(w))) else { return }
        setFrame(w, Self.frame(f, in: bounds), bounds: bounds)
    }

    // A layout's fractions of the screen as a frame in that area.
    static func frame(_ f: CGRect, in b: CGRect) -> CGRect {
        CGRect(x: b.minX + b.width * f.minX, y: b.minY + b.height * f.minY, width: b.width * f.width, height: b.height * f.height)
    }

    // Every edge that close: by default, the margins macOS can leave around tiled windows.
    static func near(_ a: CGRect, _ b: CGRect, within gap: CGFloat = 16) -> Bool {
        [a.minX - b.minX, a.minY - b.minY, a.maxX - b.maxX, a.maxY - b.maxY].allSatisfy { abs($0) <= gap }
    }

    // macOS put the window there. One that can't take just any size (a terminal, in whole lines)
    // may end a bit further off, but not one that never moved. No further off than `fills`
    // allows, so a window taken as tiled is also taken as filling its area.
    static func tiled(_ now: CGRect, from before: CGRect?, to target: CGRect) -> Bool {
        near(now, target) || now != before && near(now, target, within: edgeGap)
    }

    // Scrolls the target window a quarter of its height (or width) per step, aimed at the
    // window's center; the pointer doesn't move. Apps ignore scrolls posted to them directly,
    // so it goes through the system, and the bar lets it pass in case it sits over that spot.
    // The distance is spread over a few frames, easing out, so it glides instead of jumping;
    // steps pressed while it's still moving add to what's left.
    var scrollLeft = CGSize.zero // pixels still to scroll: positive is up / left, as wheel values
    var scrollAt = CGPoint.zero
    var scrollTimer: Timer?

    func scroll(_ steps: CGSize) {
        guard let w = frontWindow(), let f = axFrame(w) else { return }
        scrollLeft.width -= steps.width * f.width / 4
        scrollLeft.height -= steps.height * f.height / 4
        scrollAt = CGPoint(x: f.midX, y: f.midY)
        guard scrollTimer == nil else { return }
        panel.ignoresMouseEvents = true
        scrollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            // A quarter of what's left each frame: fast at first, settling in about a quarter second.
            let dx = Self.scrollPart(scrollLeft.width), dy = Self.scrollPart(scrollLeft.height)
            if dx == 0 && dy == 0 {
                t.invalidate()
                scrollTimer = nil
                scrollLeft = .zero
                panel.ignoresMouseEvents = false
                return
            }
            scrollLeft.width -= CGFloat(dx)
            scrollLeft.height -= CGFloat(dy)
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)
            e?.location = scrollAt
            e?.post(tap: .cghidEventTap)
        }
    }

    // Whole pixels to scroll this frame: a quarter of what's left, at least 1, 0 when done.
    static func scrollPart(_ left: CGFloat) -> Int32 {
        guard abs(left) >= 1 else { return 0 }
        let part = (left / 4).rounded()
        return Int32(part == 0 ? (left > 0 ? 1 : -1) : part)
    }

    // The screen most of a frame (AX coordinates) is on, else the one with the keyboard focus.
    static func screen(of frame: CGRect?) -> NSScreen? {
        let all = NSScreen.screens
        guard let frame, all.count > 1, let top = all.first?.frame.maxY else { return NSScreen.main }
        let frames = all.map { CGRect(x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        return mostOn(frame, frames).map { all[$0] } ?? NSScreen.main
    }

    static func mostOn(_ f: CGRect, _ screens: [CGRect]) -> Int? {
        let parts = screens.map { s in let i = s.intersection(f); return i.isNull ? 0 : i.width * i.height }
        return parts.indices.max { parts[$0] < parts[$1] }.flatMap { parts[$0] > 0 ? $0 : nil }
    }

    // A screen's visible area, in AX coordinates (top-left origin of the primary screen).
    static func bounds(of screen: NSScreen?) -> CGRect? {
        guard let v = screen?.visibleFrame, let primary = NSScreen.screens.first else { return nil }
        return CGRect(x: v.minX, y: primary.frame.maxY - v.maxY, width: v.width, height: v.height)
    }

    // Returns the window it resized, if any; nil when it didn't move or change size.
    @discardableResult
    func resizeFocused(_ cmd: Command) -> AXUIElement? {
        guard let w = focusedWindow(), let frame = axFrame(w), let bounds = Self.bounds(of: Self.screen(of: frame)),
              let target = Self.resized(frame, cmd, bounds: bounds, steps: Store.shared.resizeSteps) else { return nil }
        // Read the neighbors before the window moves, while their frames still line up.
        let id = Self.windowID(w)
        // Only on this screen: one on the next monitor, touching at the seam, isn't beside it.
        let screen = Self.screen(of: frame)
        let others = Store.shared.resizeNeighbors ? visibleWindows().filter { $0.id != id && Self.screen(of: $0.frame) == screen } : []
        setFrame(w, target, bounds: bounds)
        guard let now = axFrame(w) else { return nil }
        if Self.near(now, frame, within: 1) { return nil }
        for (i, f) in Self.neighborsResized(old: frame, new: now, others: others.map(\.frame)) {
            if let n = axWindow(others[i].pid, id: others[i].id) { setFrame(n, f, bounds: bounds) }
        }
        return w
    }

    // Windows beside an edge that moved follow it, keeping their gap: growing the left window
    // of a side-by-side pair shrinks the right one. Returns new frames by index into `others`.
    // A window counts as beside an edge when it's within 20 points and overlaps along it.
    static func neighborsResized(old: CGRect, new: CGRect, others: [CGRect]) -> [Int: CGRect] {
        let tol: CGFloat = 20
        var out: [Int: CGRect] = [:]
        for (i, o) in others.enumerated() {
            var minX = o.minX, maxX = o.maxX, minY = o.minY, maxY = o.maxY
            if o.maxY > old.minY + tol, o.minY < old.maxY - tol { // side by side
                if abs(o.minX - old.maxX) < tol { minX += new.maxX - old.maxX }
                if abs(o.maxX - old.minX) < tol { maxX += new.minX - old.minX }
            }
            if o.maxX > old.minX + tol, o.minX < old.maxX - tol { // stacked
                if abs(o.minY - old.maxY) < tol { minY += new.maxY - old.maxY }
                if abs(o.maxY - old.minY) < tol { maxY += new.minY - old.minY }
            }
            let f = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            if f != o, f.width >= 100, f.height >= 100 { out[i] = f }
        }
        return out
    }

    // Where a resize command puts a window, kept within the screen. Steps are from Settings:
    // .resize scales the window by `steps.scale` per step around its center; .resizeEdge moves an
    // edge by `steps.edge` of the screen per step, the way typed: the right and bottom edges, or the
    // left / top edge of a window against the right / bottom of the screen, like dragging the line
    // between two windows.
    static func resized(_ frame: CGRect, _ cmd: Command, bounds: CGRect, steps: ResizeSteps) -> CGRect? {
        switch cmd {
        case .resize(let n):
            let scale = pow(1 + steps.scale, CGFloat(n))
            // No smaller than 100 points a side, unless it already is.
            let side = { (now: CGFloat, most: CGFloat) in min(max(now * scale, min(now, 100)), most) }
            let size = CGSize(width: side(frame.width, bounds.width), height: side(frame.height, bounds.height))
            return CGRect(origin: center(size, in: frame, bounds: bounds), size: size)
        case .resizeEdge(let d):
            // One axis: new (start, end) of the window between the screen's bStart and bEnd.
            func edges(_ start: CGFloat, _ end: CGFloat, _ bStart: CGFloat, _ bEnd: CGFloat, _ by: CGFloat) -> (CGFloat, CGFloat) {
                let tol: CGFloat = 20, atStart = start < bStart + tol, atEnd = end > bEnd - tol
                // Against both sides: pull in the edge on the side typed away from ("re l" on a full
                // window frees its left edge), so it shrinks toward the other side.
                if atStart, atEnd, by > 0 { return (min(start + by, end - 100), end) }
                if atStart, atEnd, by < 0 { return (start, max(end + by, start + 100)) }
                // Against the far side only: the near edge is the free one, so it moves.
                if atEnd, !atStart { return (min(max(start + by, bStart), end - 100), end) }
                let size = min(max(end - start + by, 100), bEnd - bStart)
                let s = min(start, bEnd - size)
                return (s, s + size)
            }
            let x = edges(frame.minX, frame.maxX, bounds.minX, bounds.maxX, d.width * steps.edge * bounds.width)
            let y = edges(frame.minY, frame.maxY, bounds.minY, bounds.maxY, d.height * steps.edge * bounds.height)
            return CGRect(x: x.0, y: y.0, width: x.1 - x.0, height: y.1 - y.0)
        default: return nil
        }
    }

    // Target rect in AX coordinates (top-left origin of the primary screen).
    func setFrame(_ w: AXUIElement, _ target: CGRect, bounds: CGRect) {
        var origin = target.origin, size = target.size
        let before = axFrame(w)?.size
        // Size on both sides of the move: too big for the new place, the move would stop short;
        // too big for the old one, the first resize would.
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
        AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
        guard let actual = axFrame(w), !Self.sameSize(actual.size, target.size) else { return }
        var resizable: DarwinBoolean = true
        AXUIElementIsAttributeSettable(w, kAXSizeAttribute as CFString, &resizable)
        var settled = Self.settled(target, before: before ?? actual.size, actual: actual.size, resizable: resizable.boolValue, bounds: bounds)
        guard settled != actual.origin else { return }
        AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &settled)!)
    }

    // Where a window goes that didn't take the size asked for. Ones that stay well short of the
    // target are centered in it: they can't be resized, say they can and ignore being made
    // bigger, or stop at their largest. Whatever size they had before, so a second move puts
    // them where the first did. The rest only rounded it, or stopped at their smallest: they keep
    // to the target's edges, moved back only as far as it takes to stay on screen.
    static func settled(_ target: CGRect, before: CGSize, actual: CGSize, resizable: Bool, bounds: CGRect) -> CGPoint {
        let ignored = target.width > actual.width + 40 || target.height > actual.height + 40
        if !resizable || ignored { return center(actual, in: target, bounds: bounds) }
        return CGPoint(x: max(bounds.minX, min(target.minX, bounds.maxX - actual.width)),
                       y: max(bounds.minY, min(target.minY, bounds.maxY - actual.height)))
    }

    // Within a point: windows round fractional sizes, like a third of the screen.
    static func sameSize(_ a: CGSize, _ b: CGSize) -> Bool { abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1 }

    // Origin that centers a window of this size in the target, kept on screen when it's bigger.
    static func center(_ size: CGSize, in target: CGRect, bounds: CGRect) -> CGPoint {
        CGPoint(x: max(bounds.minX, min(target.midX - size.width / 2, bounds.maxX - size.width)),
                y: max(bounds.minY, min(target.midY - size.height / 2, bounds.maxY - size.height)))
    }
}

// Private Accessibility API: an AX window's CGWindowID. Read-only, works with SIP on.
@_silgen_name("_AXUIElementGetWindow") func _AXUIElementGetWindow(_ e: AXUIElement, _ id: inout CGWindowID) -> AXError

func axAttr<T>(_ e: AXUIElement, _ name: String) -> T? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
    return v as? T
}

// An attribute that should be an element. `as?` can't check CF types, so its type ID is checked.
func axElement(_ e: AXUIElement, _ name: String) -> AXUIElement? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success, let v,
          CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

// An attribute holding a point or size, nil when it's something else.
func axValue<T>(_ e: AXUIElement, _ name: String, _ type: AXValueType, _ empty: T) -> T? {
    var v: CFTypeRef?, out = empty
    guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success, let v,
          CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, type, &out) else { return nil }
    return out
}

@main
enum Main {
    static let app = App()

    static func main() {
        if CommandLine.arguments.contains("--selftest") { selfTest(); return }
        if CommandLine.arguments.contains("--desktops") { print(Desktops.read(), Snapshot.windowsBySpace().mapValues(\.count)); return }
        if let i = CommandLine.arguments.firstIndex(of: "--run"), i + 1 < CommandLine.arguments.count {
            DistributedNotificationCenter.default().postNotificationName(
                App.runNotification, object: CommandLine.arguments[i + 1], deliverImmediately: true)
            return
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.delegate = app
        NSApplication.shared.run()
    }}
