import AppKit
import Carbon
import CoreAudio
import SwiftUI

// Run with --selftest: checks the parsing, geometry and bar logic without touching any window.
extension Main {
    static func selfTest() {
        let d = CommandDef.defaults
        precondition(Command.parse("o Safari", d) == .open("Safari"))
        precondition(Command.parse("o Visual Studio Code", d) == .open("Visual Studio Code"))
        precondition(Command.parse("t saf", d) == .focus("saf"))
        precondition(Command.parse("t h", d) == .focusWindow(.left))
        precondition(Command.parse("t ho", d) == .focus("ho"))
        precondition(Command.parse("vol set 50", d) == .volume(app: nil, .set(50)))
        precondition(Command.parse("vol set 101", d) == nil)
        precondition(Command.parse("vol kk", d) == .volume(app: nil, .step(2)))
        precondition(Command.parse("vol j", d) == .volume(app: nil, .step(-1)))
        precondition(Command.parse("vol m", d) == .volume(app: nil, .mute))
        precondition(Command.parse("vol out", d) == nil)
        precondition(Command.parse("vol out MacBook Pro Speakers", d) == .volume(app: nil, .output("MacBook Pro Speakers")))
        precondition(Command.parse("vol google chrome set 30", d) == .volume(app: "google chrome", .set(30)))
        precondition(Command.parse("vol safari k", d) == .volume(app: "safari", .step(1)))
        precondition(Command.parse("vol h", d) == nil) // left and right don't change it; "h" is an app name
        precondition(Command.parse("vol safari out air", d) == .volume(app: "safari", .output("air")))
        precondition(Command.parse("vol safari", d) == nil)
        precondition(App.widestRunMiddle([0, 8, 16, 24, 32, 40], [true, false, true, true, true, false]) == 24)
        precondition(App.widestRunMiddle([0, 8], [false, false]) == nil && App.widestRunMiddle([0, 8], [true, true]) == 4)
        var broken = d
        broken[broken.firstIndex { $0.id == "left" }!].trigger = " "
        broken[broken.firstIndex { $0.id == "leftThird" }!].trigger = "  "
        broken[broken.firstIndex { $0.id == "top" }!].enabled = false
        let fixed = Store.repairDirections(broken)
        precondition(fixed.first { $0.id == "left" }?.trigger == "h" && fixed.first { $0.id == "leftThird" }?.trigger == "hh")
        precondition(fixed.first { $0.id == "top" }?.enabled == false && Store.repairDirections(d) == d)
        precondition(Command.parse("pp", d) == .media(.playPause) && Command.parse("nx", d) == .media(.next))
        precondition(Command.parse("ff", d) == .media(.skip(10)) && Command.parse("rw", d) == .media(.skip(-10)))
        precondition(Command.parse("ff 3", d) == nil)
        // Every tap output channel gets the tap's left, right, left, … at the gain.
        var src: [Float32] = [1, 2, 3, 4], dst = [Float32](repeating: 9, count: 6)
        src.withUnsafeMutableBytes { sb in dst.withUnsafeMutableBytes { db in
            var inList = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: 16, mData: sb.baseAddress))
            var outList = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: 24, mData: db.baseAddress))
            if #available(macOS 14.2, *) { AppRoute.copy(&inList, &outList, gain: 0.5) }
        } }
        precondition(dst == [0.5, 1, 1.5, 2, 0, 0]) // frames past the tap's are silent
        let tiles = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 200, y: 0, width: 100, height: 100),
                     CGRect(x: 200, y: 200, width: 100, height: 100), CGRect(x: 400, y: 150, width: 100, height: 100)]
        precondition(App.neighbor(of: tiles[0], in: tiles, toward: .right, skip: 0) == 1)
        precondition(App.neighbor(of: tiles[1], in: tiles, toward: .bottom, skip: 1) == 2)
        precondition(App.neighbor(of: tiles[1], in: tiles, toward: .left, skip: 1) == 0)
        precondition(App.neighbor(of: tiles[0], in: tiles, toward: .top, skip: 0) == nil)
        let leftHalf = CGRect(x: 0, y: 0, width: 500, height: 800), rightHalf = CGRect(x: 510, y: 0, width: 490, height: 800)
        precondition(App.neighborsResized(old: leftHalf, new: CGRect(x: 0, y: 0, width: 600, height: 800), others: [rightHalf, tiles[0]])
                     == [0: CGRect(x: 610, y: 0, width: 390, height: 800)])
        precondition(Command.fillAreas(Command.layoutRect(.left)!) == [Command.layoutRect(.right)!])
        precondition(Command.fillAreas(Command.layoutRect(.bottom)!) == [Command.layoutRect(.top)!])
        precondition(Command.fillAreas(Command.layoutRect(.rightThird)!) == [.leftThird, .centerThird].map { Command.layoutRect($0)! })
        precondition(Command.fillAreas(Command.layoutRect(.leftThird)!) == [.rightThird, .centerThird].map { Command.layoutRect($0)! })
        precondition(Command.fillAreas(Command.layoutRect(.centerThird)!).count == 2)
        precondition(Command.fillAreas(Command.layoutRect(.leftTwoThirds)!).map { [$0.minX, $0.width].map { ($0 * 3).rounded() } } == [[2, 1]])
        precondition(Command.fillAreas(Command.layoutRect(.rightTwoThirds)!) == [Command.layoutRect(.leftThird)!])
        var aka = d
        aka[aka.firstIndex { $0.id == "full" }!].aliases = "full max"
        precondition(Command.parse("full", aka) == .layout(Command.layoutRect(.full)!) && Command.parse("max", aka) == Command.parse("f", aka))
        precondition(Command.parse("full", d) == nil)
        precondition(Command.parse("hl", d) == .layout(Command.layoutRect(.leftTwoThirds)!))
        precondition(Command.parse("←→", d) == .layout(Command.layoutRect(.leftTwoThirds)!))
        precondition(Command.fillAreas(Command.layoutRect(.topLeft)!) == [.topRight, .bottomLeft, .bottomRight].map { Command.layoutRect($0)! })
        precondition(Command.fillAreas(Command.layoutRect(.bottomRight)!) == [.bottomLeft, .topRight, .topLeft].map { Command.layoutRect($0)! })
        precondition([.full, .center].allSatisfy { Command.fillAreas(Command.layoutRect($0)!).isEmpty })
        let rightArea = CGRect(x: 500, y: 0, width: 500, height: 800)
        precondition(App.fills(CGRect(x: 505, y: 0, width: 495, height: 800), rightArea))
        precondition(!App.fills(CGRect(x: 0, y: 0, width: 1000, height: 800), rightArea)) // full-screen window behind
        precondition(!App.fills(CGRect(x: 0, y: 0, width: 500, height: 800), rightArea)) // the placed half
        precondition(!App.fills(CGRect(x: 667, y: 0, width: 333, height: 800), rightArea)) // a third in the half
        precondition(App.frame(Command.layoutRect(.right)!, in: CGRect(x: 0, y: 25, width: 1000, height: 800))
                     == CGRect(x: 500, y: 25, width: 500, height: 800))
        precondition(App.near(CGRect(x: 508, y: 33, width: 484, height: 784), CGRect(x: 500, y: 25, width: 500, height: 800)))
        precondition(!App.near(CGRect(x: 600, y: 25, width: 400, height: 800), CGRect(x: 500, y: 25, width: 500, height: 800)))
        precondition(!App.fills(CGRect(x: 600, y: 300, width: 100, height: 100), rightArea)) // a small one
        precondition(Command.parse("d 2", d) == .ctrlKey(19))
        precondition(Command.parse("d l", d) == .ctrlKey(124))
        precondition(Command.parse("d 0", d) == nil)
        precondition(Command.parse("mwd 3", d) == .moveToDesktop(20))
        precondition(Command.parse("mwd h", d) == .moveToDesktop(123))
        precondition(Command.parse("mwd", d) == nil)
        precondition(Command.parse("h", d) == .layout(CGRect(x: 0, y: 0, width: 0.5, height: 1)))
        precondition(Command.parse("set", d) == .settings)
        precondition(Command.parse("mt", d) == .tabToWindow(nil))
        precondition(Command.parse("mt h", d) == .tabToWindow(CGRect(x: 0, y: 0, width: 0.5, height: 1)))
        precondition(Command.parse("mt f", d) == .tabToWindow(CGRect(x: 0, y: 0, width: 1, height: 1)))
        precondition(Command.parse("mt x", d) == nil)
        precondition(Command.parse("nt", d) == .keys(HotKey(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(cmdKey), label: "⌘T")))
        precondition(Command.parse("ct", d) == .keys(HotKey(keyCode: UInt32(kVK_ANSI_W), modifiers: UInt32(cmdKey), label: "⌘W")))
        precondition(Command.parse("tn", d) == .switchTab(next: true))
        precondition(Command.parse("tp", d) == .switchTab(next: false))
        precondition(Command.parse("fw", d) == .history(forward: true))
        precondition(Command.parse("bk", d) == .history(forward: false))
        precondition(Command.parse("mt o", d) == nil) // only layout triggers allowed
        precondition(Command.parse("o", d) == nil)
        precondition(Command.parse("", d) == nil)
        // Renamed trigger works, old one doesn't; hidden command doesn't run.
        var custom = d
        custom[custom.firstIndex { $0.id == "open" }!].trigger = "open"
        custom[custom.firstIndex { $0.id == "left" }!].enabled = false
        precondition(Command.parse("open Safari", custom) == .open("Safari"))
        precondition(Command.parse("o Safari", custom) == nil)
        precondition(Command.parse("h", custom) == nil)

        // Palette: filtering and Enter on the selected row.
        let p = Palette()
        p.defs = { d }
        var submitted: String?
        p.submit = { submitted = $0 }
        precondition(p.matches.count == d.count)
        p.text = "c"
        precondition(p.matches.first?.id == "center") // exact trigger first
        p.text = "half"
        precondition(Set(p.matches.map(\.id)) == ["left", "right", "top", "bottom"])
        p.text = "o Saf"
        precondition(p.matches.map(\.id) == ["open"])
        p.text = "o"
        p.enter()
        precondition(p.text == "o " && submitted == nil) // needs an app name, so fill trigger
        p.text = "f"
        p.enter()
        precondition(submitted == "f")
        p.text = "o Safari"
        p.enter()
        precondition(submitted == "o Safari")
        var continued: String?
        p.submitContinuing = { continued = $0 }
        p.text = "h"
        p.enter(continuing: true)
        precondition(continued == "h")

        // Desktops: full-screen spaces (type 4) aren't numbered.
        let fake: [[String: Any]] = [[
            "Current Space": ["ManagedSpaceID": 7],
            "Spaces": [["ManagedSpaceID": 3, "type": 0], ["ManagedSpaceID": 9, "type": 4], ["ManagedSpaceID": 7, "type": 0]],
        ]]
        precondition(Desktops.parse(fake) == Desktops(ids: [3, 7], currentID: 7) && Desktops.parse(fake).current == 2)
        precondition(Desktops.parse([]) == Desktops())
        p.desktops = Desktops(ids: [10, 20, 30, 40], currentID: 20)
        p.text = "d"
        precondition(p.desktopCommand?.id == "desktop" && p.desktopTarget == nil)
        p.text = "mwd h"
        precondition(p.desktopCommand?.id == "move" && p.desktopTarget == 1)
        p.text = "d 4"
        precondition(p.desktopTarget == 4)
        p.text = "f"
        precondition(p.desktopCommand == nil)
        // Minimal style key-cap blocks.
        precondition(Palette.keyBlocks("", showSpaces: false) == [""]) // empty block on open
        precondition(Palette.keyBlocks("o Safari", showSpaces: false) == ["o", "Safari"])
        precondition(Palette.keyBlocks("o Safari", showSpaces: true) == ["o", "␣", "Safari"])
        precondition(Palette.keyBlocks("o ", showSpaces: false) == ["o", ""]) // space pops a new block
        precondition(Palette.keyBlocks("   ", showSpaces: false) == [""])
        precondition(Palette.keyBlocks("d ", showSpaces: true) == ["d", "␣", ""])
        precondition(Palette.keyBlocks("←↓", showSpaces: false) == ["←↓"])
        precondition(Palette.spacedArrows("←↓") == "←\u{2009}↓")
        precondition(Palette.spacedArrows("set") == "set")
        precondition(Palette.spacedArrows("kkkkkkk") == "k×7" && Palette.spacedArrows("llj") == "llj")
        precondition(Palette.spacedArrows("lllhhh") == "l×3h×3")
        // Arrow keys type h j k l, adding the space after a command that takes a direction.
        let r = Palette()
        r.defs = { d }
        r.typeArrow("←")
        precondition(r.text == "←" && r.matches.first?.id == "left")
        precondition(Command.parse("←", d) == .layout(CGRect(x: 0, y: 0, width: 0.5, height: 1)))
        precondition(Command.parse("↓", d) == .layout(CGRect(x: 0, y: 0.5, width: 1, height: 0.5)))
        r.text = "mt"
        r.typeArrow("←")
        precondition(r.text == "mt ←")
        precondition(Command.parse("mt ←", d) == .tabToWindow(CGRect(x: 0, y: 0, width: 0.5, height: 1)))
        r.text = "mwd "
        r.typeArrow("→")
        precondition(r.text == "mwd →" && Command.parse("d →", d) == .ctrlKey(124)) // d's arrows go at once; see below
        // h j k l add the space too, unless they start another trigger.
        r.text = "mwd"
        precondition(r.typeDirection("h") && r.text == "mwd h")
        r.text = "mt"
        precondition(r.typeDirection("h") && r.text == "mt h" && !r.typeDirection("x"))
        r.text = "h"
        precondition(!r.typeDirection("k")) // "hk" is the top-left corner, typed as usual
        r.text = ""
        precondition(!r.typeDirection("h"))
        var dh = d
        dh[dh.firstIndex { $0.id == "settings" }!].trigger = "dh"
        r.defs = { dh }
        r.text = "d"
        precondition(!r.typeDirection("h")) // "dh" is a trigger now
        r.defs = { d }
        precondition(Command.parse("d ↑", d) == nil) // desktops only go left/right
        var renamed = d
        renamed[renamed.firstIndex { $0.id == "left" }!].trigger = "a"
        precondition(Command.parse("←", renamed) == .layout(CGRect(x: 0, y: 0, width: 0.5, height: 1)))

        // Layout preview follows the typed or highlighted window command.
        let q = Palette()
        q.defs = { d }
        q.text = "h"
        precondition(q.layoutPreview == CGRect(x: 0, y: 0, width: 0.5, height: 1))
        q.text = "mt l"
        precondition(q.layoutPreview == CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        q.text = "o Safari"
        precondition(q.layoutPreview == nil)
        q.text = "ha" // no exact match; selected row "Left Half" (title match) still previews
        precondition(q.layoutPreview == CGRect(x: 0, y: 0, width: 0.5, height: 1))
        // Thirds and quarters, by trigger, by arrows, and after t.
        // Checked against plain numbers: CGRect also takes Ints, where 1 / 3 is 0.
        precondition(Command.layoutRect(.leftThird)!.width > 0.33 && Command.layoutRect(.leftThird)!.width < 0.34)
        precondition(Command.layoutRect(.rightThird)!.minX > 0.66)
        precondition(Command.parse("hh", d) == .layout(CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1)))
        precondition(Command.parse("ll", d) == .layout(CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1)))
        precondition(Command.parse("hk", d) == .layout(CGRect(x: 0, y: 0, width: 0.5, height: 0.5)))
        precondition(Command.parse("lj", d) == .layout(CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)))
        precondition(Command.parse("←↑", d) == Command.parse("hk", d))
        precondition(Command.parse("↑←", d) == Command.parse("hk", d))
        precondition(Command.parse("→↓", d) == Command.parse("lj", d))
        precondition(Command.parse("↓↓", d) == nil)
        precondition(Command.parse("kh", d) == Command.parse("hk", d))
        precondition(Command.parse("jl", d) == Command.parse("lj", d))
        precondition(Command.parse("h↑", d) == Command.parse("hk", d))
        precondition(Command.parse("kj", d) == nil) // up + down is no corner
        precondition(Command.parse("←←", d) == Command.parse("hh", d))
        precondition(Command.parse("→→", d) == Command.parse("ll", d))
        precondition(Command.parse("mt ←←", d) == .tabToWindow(Command.layoutRect(.leftThird)))
        precondition(Command.parse("mt kh", d) == .tabToWindow(CGRect(x: 0, y: 0, width: 0.5, height: 0.5)))
        precondition(Command.parse("mt jk", d) == .tabToWindow(CGRect(x: 1.0 / 3, y: 0, width: 1.0 / 3, height: 1)))
        let t = Palette()
        t.defs = { d }
        t.text = "h"
        precondition(t.matches.first?.id == "left") // "h" alone still means left half
        t.typeArrow("←")
        t.text = "←"
        t.typeArrow("↑")
        precondition(t.text == "←↑" && t.layoutPreview == CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        t.text = "kh"
        precondition(t.matches.first?.id == "topLeft")
        // Direction keys: changing them renames every trigger built from them, all at once.
        let ijkl = CommandDef.setDirections(Array("jkil").map(String.init), in: d)
        func trig(_ a: Action, _ defs: [CommandDef]) -> String { defs.first { $0.id == a.rawValue }!.trigger }
        precondition(trig(.left, ijkl) == "j" && trig(.bottom, ijkl) == "k" && trig(.top, ijkl) == "i")
        precondition(trig(.leftThird, ijkl) == "jj" && trig(.bottomLeft, ijkl) == "jk" && trig(.topRight, ijkl) == "li")
        precondition(trig(.centerThird, ijkl) == "ki")
        precondition(Command.parse("d j", ijkl) == .ctrlKey(123) && Command.parse("d h", ijkl) == nil)
        precondition(Command.parse("ij", ijkl) == Command.parse("hk", d))
        precondition(Command.spell("<left> <right>", ijkl) == "j l")
        var off = d
        off[off.firstIndex { $0.id == "left" }!].enabled = false
        precondition(Command.parse("d h", off) == .ctrlKey(123)) // direction key works with Left Half off
        // The empty key cap names the argument once a command and a space are typed.
        let h = Palette()
        h.defs = { d }
        h.text = "o "
        precondition(h.argPlaceholder == "app  that app\nfi name  a file\nfo name  a folder")
        h.text = "d"
        precondition(h.argPlaceholder == nil)
        h.text = "mt  "
        precondition(h.argPlaceholder == "nothing  new window\nh l k j f c  placed there") // one option per line, keys spelled
        h.text = "d 2"
        precondition(h.argPlaceholder == nil)
        h.text = "h "
        precondition(h.argPlaceholder == nil)
        // Recorded shortcuts need Control, Option or Command, and read like the menu bar.
        func keyEvent(_ f: NSEvent.ModifierFlags, _ chars: String, _ code: Int) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0,
                             context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false,
                             keyCode: UInt16(code))!
        }
        precondition(HotKey(event: keyEvent([.option], " ", kVK_Space)) == .standard)
        precondition(HotKey(event: keyEvent([.command, .shift], "k", kVK_ANSI_K))?.label == "⇧⌘ K")
        precondition(HotKey.display("⇧⌘ K", symbols: false) == "Shift Command K")
        precondition(HotKey.display("⌥ Space", symbols: false) == "Option Space")
        precondition(HotKey.display("⌃ Return", symbols: true) == "⌃ ↩" && HotKey.display("Esc", symbols: true) == "⎋")
        precondition(HotKey.display("⇧⌘ K", symbols: true) == "⇧⌘ K" && HotKey.display("↩", symbols: false) == "Return")
        precondition(HotKey(event: keyEvent([.shift], "k", kVK_ANSI_K)) == nil)
        precondition(Command.parse("+", d) == .resize(1) && Command.parse("-", d) == .resize(-1))
        precondition(Command.parse("re l", d) == .resizeEdge(CGSize(width: 1, height: 0)))
        precondition(Command.parse("re hh", d) == .resizeEdge(CGSize(width: -2, height: 0)))
        precondition(Command.parse("re →↓", d) == .resizeEdge(CGSize(width: 1, height: 1)))
        // Grow then shrink by the same step lands back on the original size.
        let unit = CGRect(x: 0, y: 0, width: 1000, height: 1000), steps = ResizeSteps(scale: 0.2, edge: 0.1)
        let grown = App.resized(CGRect(x: 100, y: 100, width: 400, height: 400), .resize(1), bounds: unit, steps: steps)!
        precondition(abs(grown.width - 480) < 0.001)
        precondition(abs(App.resized(grown, .resize(-1), bounds: unit, steps: steps)!.width - 400) < 0.001)
        precondition(App.resized(CGRect(x: 0, y: 0, width: 400, height: 400), .resizeEdge(CGSize(width: 2, height: 0)),
                                 bounds: unit, steps: steps)!.width == 600)
        // A window against the right side moves its left edge: h grows it, l shrinks it.
        let right = CGRect(x: 600, y: 0, width: 400, height: 1000)
        precondition(App.resized(right, .resizeEdge(CGSize(width: -1, height: 0)), bounds: unit, steps: steps)
                     == CGRect(x: 500, y: 0, width: 500, height: 1000))
        precondition(App.resized(right, .resizeEdge(CGSize(width: 2, height: 0)), bounds: unit, steps: steps)
                     == CGRect(x: 800, y: 0, width: 200, height: 1000))
        precondition(App.resized(right, .resizeEdge(CGSize(width: 9, height: 0)), bounds: unit, steps: steps)!.width == 100)
        precondition(App.resized(right, .resizeEdge(CGSize(width: -9, height: 0)), bounds: unit, steps: steps) == unit)
        // Full screen: l frees the left edge, h the right one; j frees the top.
        precondition(App.resized(unit, .resizeEdge(CGSize(width: 2, height: 0)), bounds: unit, steps: steps)
                     == CGRect(x: 200, y: 0, width: 800, height: 1000))
        precondition(App.resized(unit, .resizeEdge(CGSize(width: -1, height: 1)), bounds: unit, steps: steps)
                     == CGRect(x: 0, y: 100, width: 900, height: 900))
        // Against the bottom: k grows it up.
        precondition(App.resized(CGRect(x: 0, y: 500, width: 400, height: 500), .resizeEdge(CGSize(width: 0, height: -1)),
                                 bounds: unit, steps: steps) == CGRect(x: 0, y: 400, width: 400, height: 600))
        precondition(Command.parse("re x", d) == nil && Command.parse("re", d) == nil)
        precondition(Command.parse("mt +", d) == nil)
        precondition(Command.parse("s j", d) == .scroll(CGSize(width: 0, height: 1)))
        precondition(Command.parse("s kk", d) == .scroll(CGSize(width: 0, height: -2)))
        precondition(Command.parse("s ↓", d) == .scroll(CGSize(width: 0, height: 1)) && Command.parse("s", d) == nil)
        // Scrolling runs as each key is typed, without Enter, and leaves "s " ready.
        let sp = Palette()
        sp.defs = { d }
        var scrolled: [Command] = []
        sp.live = { scrolled.append($0) }
        sp.text = "s "
        precondition(sp.scrollKey("j") && scrolled == [.scroll(CGSize(width: 0, height: 1))])
        precondition(sp.scrollKey("k") && scrolled.last == .scroll(CGSize(width: 0, height: -1)))
        sp.typeArrow("↑")
        precondition(scrolled.last == .scroll(CGSize(width: 0, height: -1)) && scrolled.count == 3 && sp.text == "s ")
        precondition(!sp.scrollKey("x")) // other keys type as usual
        // "d" + left / right goes to that desktop at once, the key never typed; numbers still are.
        let dm = Palette()
        dm.defs = { d }
        var switched: [Command] = []
        dm.live = { switched.append($0) }
        dm.desktopInstant = { true } // not whatever Settings holds
        dm.text = "d"
        precondition(dm.typeDirection("l") && dm.text == "d " && switched == [.ctrlKey(124)])
        dm.typeArrow("←")
        precondition(switched.last == .ctrlKey(123) && dm.text == "d ")
        precondition(!dm.desktopKey("2") && !dm.desktopKey("j"))
        // Set to pick first: left / right move the highlight in the strip, Return goes there.
        dm.desktopInstant = { false }
        dm.desktops = Desktops(ids: [10, 20, 30], currentID: 20)
        var went: String?
        dm.submit = { went = $0 }
        dm.text = "d"
        precondition(dm.typeDirection("l") && dm.desktopTarget == 3 && switched.count == 2)
        precondition(dm.typeDirection("l") && dm.desktopTarget == 3) // stops at the last
        dm.typeArrow("←")
        dm.typeArrow("←")
        precondition(dm.desktopTarget == 1 && dm.text == "d ")
        dm.enter()
        precondition(went == "d 1")
        sp.text = "s"
        precondition(sp.typeDirection("j") && sp.text == "s " && scrolled.count == 4) // no space needed
        sp.text = "o "
        precondition(!sp.scrollKey("j")) // only after the scroll command
        // Volume mode: "vol " and "vol <app> " step the volume as keys are pressed.
        sp.volumeKeys = { "" } // the default, whatever this Mac's Settings say
        sp.text = "vol"
        precondition(sp.typeDirection("j") && sp.text == "vol " && scrolled.last == .volume(app: nil, .step(-1)))
        precondition(sp.typeDirection("k") && scrolled.last == .volume(app: nil, .step(1)))
        precondition(!sp.typeDirection("h") && !sp.typeDirection("l") && sp.text == "vol ") // only down and up
        sp.text = "vol google chrome "
        precondition(sp.typeDirection("k") && sp.text == "vol google chrome " && scrolled.last == .volume(app: "google chrome", .step(1)))
        sp.text = "vol set "
        precondition(!sp.typeDirection("j")) // types as usual after set, m and out
        sp.text = "vol saf"
        precondition(!sp.typeDirection("l")) // inside a name
        // Two keys of its own: only those (and arrows) step; h and l type an app name.
        sp.volumeKeys = { "-=" }
        sp.text = "vol"
        precondition(sp.typeDirection("=") && sp.text == "vol " && scrolled.last == .volume(app: nil, .step(1)))
        precondition(sp.typeDirection("-") && scrolled.last == .volume(app: nil, .step(-1)))
        precondition(!sp.typeDirection("h") && !sp.typeDirection("j"))
        sp.typeArrow("↓")
        precondition(scrolled.last == .volume(app: nil, .step(-1)) && sp.text == "vol ")
        sp.volumeKeys = { "all" } // both: h and j lower it, k and l raise it
        precondition(sp.typeDirection("h") && scrolled.last == .volume(app: nil, .step(-1)))
        precondition(sp.typeDirection("l") && scrolled.last == .volume(app: nil, .step(1)) && sp.text == "vol ")
        sp.volumeKeys = { "" }
        // Tab mode: "ts " switches tabs as left / right are pressed; up / down type as usual.
        sp.text = "ts"
        precondition(sp.typeDirection("l") && sp.text == "ts " && scrolled.last == .switchTab(next: true))
        sp.typeArrow("←")
        precondition(scrolled.last == .switchTab(next: false) && sp.text == "ts ")
        precondition(!sp.tabKey("j") && !sp.tabKey("x"))
        // Arrow mode: "ar " presses an arrow key for each direction key; other keys type as usual.
        sp.text = "ar"
        precondition(sp.typeDirection("j") && sp.text == "ar " && scrolled.last == .arrow(.bottom))
        sp.typeArrow("←")
        precondition(scrolled.last == .arrow(.left) && sp.text == "ar " && !sp.arrowKey("x"))
        sp.text = "se"
        precondition(sp.typeDirection("l") && sp.text == "se " && scrolled.last == .pressKeys(Command.selectKeys(.right)!))
        precondition(sp.arrowKey("k") && scrolled.last == .pressKeys(Command.selectKeys(.top)!))
        precondition(Command.parse("cp", d) == .keys(HotKey(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey), label: "⌘ C")))
        let opt: CGEventFlags = [.maskNumericPad, .maskSecondaryFn, .maskAlternate, .maskShift]
        let plain: CGEventFlags = [.maskNumericPad, .maskSecondaryFn]
        let move: CGEventFlags = [.maskNumericPad, .maskSecondaryFn, .maskAlternate]
        precondition(Command.parse("cp h", d) == .pressKeys([KeyPress(key: 123, flags: opt), KeyPress(key: 8, flags: .maskCommand), KeyPress(key: 124, flags: plain)]))
        precondition(Command.parse("cpw h", d) == .pressKeys([KeyPress(key: 123, flags: move), KeyPress(key: 124, flags: opt), KeyPress(key: 8, flags: .maskCommand), KeyPress(key: 124, flags: plain)]))
        precondition(Command.parse("cpw l", d) == .pressKeys([KeyPress(key: 124, flags: move), KeyPress(key: 123, flags: opt), KeyPress(key: 8, flags: .maskCommand), KeyPress(key: 123, flags: plain)]))
        precondition(Command.parse("ds", d) == .pressKeys([KeyPress(key: 124, flags: [.maskNumericPad, .maskSecondaryFn])]))
        precondition(Command.parse("ds h", d) == .pressKeys([KeyPress(key: 123, flags: [.maskNumericPad, .maskSecondaryFn])]))
        precondition(Command.parse("ds j", d) == nil)
        precondition(Command.parse("ls", d) == .pressKeys([KeyPress(key: 123, flags: [.maskNumericPad, .maskSecondaryFn, .maskCommand])]))
        precondition(Command.parse("le", d) == .pressKeys([KeyPress(key: 124, flags: [.maskNumericPad, .maskSecondaryFn, .maskCommand])]))
        precondition(Command.parse("cpw", d) == nil && Command.parse("cpw j", d) == nil)
        precondition(Command.parse("cu →", d) == .pressKeys([KeyPress(key: 124, flags: opt), KeyPress(key: 7, flags: .maskCommand)]))
        precondition(Command.parse("cuw →", d) == .pressKeys([KeyPress(key: 124, flags: move), KeyPress(key: 123, flags: opt), KeyPress(key: 7, flags: .maskCommand)]))
        if case .pressKeys(let k) = Command.parse("cp j", d) { precondition(k.count == 4 && k.last?.key == 124) } else { preconditionFailure() }
        precondition(Command.parse("cp a", d) == .pressKeys([KeyPress(key: 0, flags: .maskCommand), KeyPress(key: 8, flags: .maskCommand), KeyPress(key: 124, flags: plain)]))
        precondition(Command.parse("cu a", d) == .pressKeys([KeyPress(key: 0, flags: .maskCommand), KeyPress(key: 7, flags: .maskCommand)]))
        precondition(Command.parse("cp k", d) == Command.parse("cp j", d) && Command.parse("cp x", d) == nil)
        precondition(Command.parse("sa", d) == .keys(HotKey(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey), label: "⌘ A")))
        precondition(Command.parse("ar", d) == nil && Command.parse("ar h", d) == nil)
        // Shift+Return on a slip ("ar i") clears it for the next command instead of beeping.
        sp.text = "ar i"
        sp.enter(continuing: true)
        precondition(sp.text == "")
        sp.text = "se "
        // Return closes the bar without switching again; tn / tp still step one tab.
        var tabClosed = false, tabSubmitted: [String] = []
        sp.cancel = { tabClosed = true }
        sp.submit = { tabSubmitted.append($0) }
        sp.enter()
        precondition(tabClosed && tabSubmitted.isEmpty && Command.parse("ts", d) == nil)
        sp.text = "tp"
        precondition(!sp.typeDirection("h") && sp.text == "tp") // h types as usual after tp
        // Pointer: "mo " halves the screen per key, "ms " steps, uppercase nudges, Return clicks.
        precondition(Command.parse("mo", d) == .click(right: false, count: 1) && Command.parse("ms r", d) == .click(right: true, count: 1))
        precondition(Command.parse("mo 2", d) == .click(right: false, count: 2) && Command.parse("mo x", d) == nil)
        let ctrlC = HotKey(keyCode: 8, modifiers: UInt32(controlKey), label: "⌃ C")
        let ghostty = [CommandDef(id: "a", trigger: "cp", shortcut: ctrlC), CommandDef(id: "b", trigger: "cl", shortcut: ctrlC)] + d
        precondition(Command.parse("cp", ghostty) == .keys(ctrlC) && Command.parse("cp x", ghostty) == nil)
        precondition(Command.parse("cl", ghostty) == .keys(ctrlC)) // the app's trigger wins over a built-in
        precondition(Command.parse("cp", d) != .keys(ctrlC)) // elsewhere cp is the built-in Copy
        precondition(ctrlC.eventFlags == .maskControl)
        precondition(HotKey(keyCode: 0, modifiers: UInt32(cmdKey | shiftKey), label: "").eventFlags == [.maskCommand, .maskShift])
        precondition(ghostty[0].title == HotKey.display("⌃ C") && CommandDef(id: "a", trigger: "cp", name: "Close process").title == "Close process")
        precondition(Updater.isNewer("0.3.0", than: "0.2.0") && Updater.isNewer("0.10.0", than: "0.9.1"))
        precondition(!Updater.isNewer("0.2.0", than: "0.2.0") && !Updater.isNewer("0.2", than: "0.2.0") && !Updater.isNewer("0.1.9", than: "0.2.0"))
        let rel = #"{"tag_name":"v0.3.0","html_url":"https://github.com/POSTTTT/Normalcy/releases/tag/v0.3.0","assets":[{"name":"notes.txt","browser_download_url":"https://github.com/x"},{"name":"Normalcy-0.3.0.zip","browser_download_url":"https://github.com/POSTTTT/Normalcy/releases/download/v0.3.0/Normalcy-0.3.0.zip"}]}"#
        precondition(Updater.parse(Data(rel.utf8))?.version == "0.3.0" && Updater.parse(Data(rel.utf8))?.zip.lastPathComponent == "Normalcy-0.3.0.zip")
        precondition(Updater.parse(Data(rel.replacingOccurrences(of: "https://github.com/POSTTTT", with: "http://evil.example").utf8)) == nil)
        precondition(Updater.parse(Data("{}".utf8)) == nil)
        let hp = Palette()
        hp.defs = { d }
        var clicked: [Command] = []
        hp.clickHint = { clicked.append($0) }
        hp.loadHints = { [CGRect(x: 100, y: 50, width: 20, height: 10), CGRect(x: 0, y: 0, width: 40, height: 20)] }
        hp.text = "cl "
        precondition(hp.hints.map(\.label) == ["a", "s"] && hp.hints[0].frame.minY == 0) // top first
        hp.text = "cl q"
        precondition(hp.text == "cl " && clicked.isEmpty) // no such label: key dropped
        hp.text = "cl s"
        precondition(clicked == [.clickAt(CGPoint(x: 110, y: 55), right: false, count: 1)])
        hp.text = "cl r"
        precondition(hp.visibleHints.count == 2) // r is a right-click, not a label
        hp.text = "cl ra"
        precondition(clicked.last == .clickAt(CGPoint(x: 20, y: 10), right: true, count: 1))
        hp.text = "cl 2a"
        precondition(clicked.last == .clickAt(CGPoint(x: 20, y: 10), right: false, count: 2))
        hp.text = ""
        precondition(hp.hints.isEmpty)
        var ran: [String] = []
        hp.submitContinuing = { ran.append($0) }
        for t in ["s ", "re ", "cl ", "cl a"] {
            hp.text = t
            hp.enter(continuing: true)
            precondition(hp.text == "" && ran.isEmpty, t) // Shift+Enter finishes the mode, bar stays
        }
        hp.text = "d 0"
        hp.enter(continuing: true)
        precondition(ran == ["d 0"] && hp.text == "") // a wrong argument still goes through to beep, then clears
        let many = Palette.labeled((0..<30).map { CGRect(x: CGFloat($0), y: 0, width: 1, height: 1) })
        precondition(many.count == 30 && many[0].label == "aa" && many[9].label == "sa" && Set(many.map(\.label)).count == 30)
        precondition(Palette.labeled([]).isEmpty)
        let pt = Palette()
        pt.defs = { d }
        pt.pointerStep = { 50 }
        pt.pointerPreview = { true }
        pt.pointerKeys = { "" }
        var moved: [Command] = []
        pt.live = { moved.append($0) }
        pt.screen = CGRect(x: 0, y: 100, width: 1000, height: 800)
        pt.text = "mo"
        precondition(pt.typeDirection("l") && pt.text == "mo " && pt.pointerArea == CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        precondition(moved.last == .pointerTo(CGPoint(x: 750, y: 500)))
        precondition(pt.pointerKey("k") && pt.pointerArea == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
        precondition(pt.layoutPreview == pt.pointerArea)
        pt.pointerPreview = { false }
        precondition(pt.layoutPreview == nil)
        pt.pointerPreview = { true }
        precondition(pt.pointerKey("H") && moved.last == .pointerBy(CGSize(width: -10, height: 0)))
        precondition(pt.pointerKey(" ") && pt.text == "mo " && pt.pointerArea == CGRect(x: 0, y: 0, width: 1, height: 1))
        precondition(moved.last == .pointerTo(CGPoint(x: 500, y: 500)))
        precondition(pt.pointerKey("k") && pt.pointerArea == CGRect(x: 0, y: 0, width: 1, height: 0.5))
        pt.enter()
        precondition(pt.pointerArea == CGRect(x: 0, y: 0, width: 1, height: 1))
        pt.text = "mo "
        precondition(pt.pointerKey("h") && pt.pointerArea.width == 0.5)
        pt.escape()
        precondition(pt.text == "" && pt.pointerArea == CGRect(x: 0, y: 0, width: 1, height: 1)) // Esc starts over too
        pt.text = "ms "
        precondition(pt.pointerKey("j") && moved.last == .pointerBy(CGSize(width: 0, height: 50)))
        precondition(!pt.pointerKey("x"))
        pt.text = "s "
        precondition(!pt.pointerKey("j")) // only after a pointer command
        // mo / ms with their own keys (W A S D): those move, h j k l are typed as usual.
        pt.pointerKeys = { "aswd" }
        pt.text = "mo"
        precondition(pt.typeDirection("d") && pt.text == "mo " && pt.pointerArea == CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        precondition(pt.pointerKey("w") && pt.pointerArea == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
        precondition(!pt.pointerKey("l") && pt.pointerKey("→")) // arrows always work
        precondition(pt.pointerKey("S") && moved.last == .pointerBy(CGSize(width: 0, height: 10)))
        pt.text = "mwd"
        precondition(pt.typeDirection("h") && pt.text == "mwd h") // other commands keep the window keys
        pt.pointerKeys = { "" }
        // Resizes preview where the window will go.
        let rp = Palette()
        rp.defs = { d }
        rp.steps = { ResizeSteps() }
        rp.screen = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        rp.window = CGRect(x: 100, y: 100, width: 400, height: 400)
        rp.text = "re l"
        precondition(rp.layoutPreview == CGRect(x: 0.1, y: 0.1, width: 0.45, height: 0.4))
        rp.text = "o Safari"
        precondition(rp.layoutPreview == nil) // resizing isn't a place for a new tab window
        // A window that kept its size is centered in the target area, and stays on screen.
        let screen = CGRect(x: 0, y: 25, width: 1000, height: 800)
        precondition(App.center(CGSize(width: 400, height: 300), in: screen, bounds: screen) == CGPoint(x: 300, y: 275))
        precondition(App.center(CGSize(width: 400, height: 300), in: CGRect(x: 0, y: 25, width: 500, height: 800), bounds: screen) == CGPoint(x: 50, y: 275))
        precondition(App.center(CGSize(width: 600, height: 900), in: CGRect(x: 500, y: 25, width: 500, height: 800), bounds: screen) == CGPoint(x: 400, y: 25))
        // Smooth scroll frames add up to the whole distance and stop.
        var left: CGFloat = -263, frames = 0
        while App.scrollPart(left) != 0 { left -= CGFloat(App.scrollPart(left)); frames += 1 }
        precondition(abs(left) < 1 && frames < 40)
        // "t " lists every window under its desktop, filtered by app name or title; direction keys
        // move around the grid and Enter switches to the highlighted window.
        let ap = Palette()
        ap.defs = { d }
        ap.volumeKeys = { "" }
        ap.apps = ["Discord", "Safari", "Safari Technology Preview", "Slack"].map { AppItem(name: $0) }
        ap.windows = [WindowItem(id: 1, pid: 1, app: "Discord", group: "Desktop 1"),
                      WindowItem(id: 2, pid: 2, app: "Safari", title: "Apple", group: "Desktop 1"),
                      WindowItem(id: 3, pid: 2, app: "Safari", title: "GitHub", group: "Desktop 2"),
                      WindowItem(id: 4, pid: 3, app: "Slack", group: "Full Screen")]
        var picked: String?, pickedWindow: CGWindowID?
        ap.submit = { picked = $0 }
        ap.pickWindow = { w, _ in pickedWindow = w.id }
        ap.text = "t "
        precondition(ap.windowMatches?.count == 4 && ap.appMatches == nil)
        precondition(Palette.gridRows(ap.windowMatches!) == [[0, 1], [2], [3]])
        precondition(ap.typeDirection("j") && ap.selected == 2 && ap.text == "t ") // down a row, not typed
        precondition(ap.typeDirection("k") && ap.selected == 0)
        precondition(ap.typeDirection("l") && ap.selected == 1)
        precondition(ap.typeDirection("j") && ap.selected == 2) // the row below is shorter
        precondition(ap.typeDirection("l") && ap.selected == 3 && !ap.typeDirection("x"))
        ap.text = "t git"
        precondition(ap.windowMatches?.map(\.id) == [3]) // by title
        ap.text = "t saf"
        precondition(ap.windowMatches?.map(\.id) == [2, 3])
        ap.move(1)
        ap.text = "t saf" // same text written back on a redraw keeps the highlight
        ap.enter()
        precondition(pickedWindow == 3)
        ap.previousWindow = 3
        ap.text = "t "
        precondition(ap.selected == 2) // starts on the previous window, like Cmd+Tab
        ap.text = "t s"
        precondition(ap.selected == 0) // a name typed: the best match
        ap.previousWindow = nil
        ap.text = "t"
        precondition(ap.typeDirection("l") && ap.text == "t l" && ap.windowMatches == nil) // still the nearest window
        ap.text = "o saf"
        ap.installed = [AppItem(name: "Safari", path: "/Applications/Safari.app"), AppItem(name: "Slack", path: "/Applications/Slack.app")]
        precondition(ap.appMatches?.map(\.name) == ["Safari"]) // o lists installed apps
        ap.text = "o a sl"
        precondition(ap.appMatches?.map(\.name) == ["Slack"]) // "o a" = "o"
        var searched: [String] = []
        ap.searchFiles = { name, folders, done in searched.append(name + (folders ? "/" : "")); done([AppItem(name: "r.pdf", path: "/tmp/r.pdf")]) }
        ap.text = "o fi "
        precondition(ap.appMatches == nil && searched.isEmpty) // waits for a name
        ap.text = "o fi r"
        ap.text = "o fo do"
        precondition(searched == ["r", "do/"] && ap.appMatches?.map(\.name) == ["r.pdf"])
        precondition(Command.parse("o fi /tmp/r.pdf", d) == .openPath("/tmp/r.pdf") && Command.parse("o fi r", d) == nil)
        precondition(Command.parse("o a Safari", d) == .open("Safari") && Command.parse("o fig", d) == .open("fig"))
        ap.text = "o saf"
        ap.enter()
        precondition(picked == "o Safari")
        ap.outputs = ["AirPods", "MacBook Pro Speakers"].map { AppItem(name: $0) }
        ap.currentOutput = { $0 == nil ? "MacBook Pro Speakers" : "AirPods" }
        ap.text = "vol out "
        precondition(ap.appMatches?.map(\.current) == [false, true])
        ap.text = "vol safari out "
        precondition(ap.appMatches?.map(\.current) == [true, false])
        ap.text = "vol out m"
        precondition(ap.appMatches?.map(\.name) == ["MacBook Pro Speakers"])
        ap.enter()
        precondition(picked == "vol out MacBook Pro Speakers")
        ap.text = "vol google chrome out "
        precondition(ap.appMatches?.count == 2)
        ap.enter()
        precondition(picked == "vol google chrome out AirPods")
        ap.text = "vol set 5"
        precondition(ap.appMatches == nil)
        ap.text = "vol saf"
        precondition(ap.appMatches?.map(\.name) == ["Safari", "Safari Technology Preview"] && ap.appMatches?.first?.pid == 0)
        ap.enter()
        precondition(ap.text == "vol Safari ") // filled in, ready for h j k l
        ap.text = "vol "
        precondition(ap.appMatches == nil) // the list waits for a name
        var asked: [String?] = []
        ap.volumeInfo = { asked.append($0); return nil }
        for t in ["vol", "vol ", "vol se", "vol saf", "vol google chrome j", "vol out a", "t saf"] { ap.text = t; _ = ap.volumeShown }
        // Picking a window to fill the space left: the bar shows only the name typed, no "t" or options.
        ap.text = ""
        ap.fill = CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        precondition(ap.shownText == "" && ap.argPlaceholder == nil)
        ap.text = "saf"
        precondition(ap.shownText == "saf" && ap.fill != nil)
        ap.text = ""
        precondition(ap.fill != nil && ap.shownText == "") // clearing the name doesn't leave the picker
        ap.fill = nil
        ap.text = "re hhh"
        precondition(ap.shownText == "re")
        ap.text = "re "
        precondition(ap.shownText == "re ")
        precondition(asked == [nil, nil, nil, "saf", "google chrome"]) // not after "vol out" (levels are in the list) or b
        ap.text = "d 2"
        precondition(ap.appMatches == nil) // only after b, o and vol out
        precondition(App.installedApps().contains { $0.name == "Safari" })
        // Discarding input: Ctrl+W drops a word, Esc clears before it closes.
        let e = Palette()
        var closed = false
        e.cancel = { closed = true }
        e.text = "re ←↑→ "
        e.deleteWord()
        precondition(e.text == "re ")
        e.deleteWord()
        precondition(e.text == "")
        e.text = "o Saf"
        e.escape()
        precondition(e.text == "" && !closed)
        e.escape()
        precondition(closed)
        // Every default trigger is unique.
        precondition(Set(d.map(\.trigger)).count == d.count)
        regressionTest()
        print("selftest ok")
    }

    // One check or more per bug fixed, so none comes back.
    static func regressionTest() {
        let d = CommandDef.defaults
        func palette(_ text: String = "") -> Palette {
            let p = Palette()
            p.defs = { d }
            p.volumeKeys = { "" }
            p.pointerKeys = { "" }
            p.text = text
            return p
        }
        // Apps whose names start with an invisible mark.
        var ran: [String] = [], sent: [Command] = []
        let v = palette()
        v.submit = { ran.append($0) }
        v.live = { sent.append($0) }
        v.apps = ["\u{200E}WhatsApp", "Microsoft Outlook", "Outlook"].map { AppItem(name: $0) }
        v.windows = [WindowItem(id: 1, pid: 1, app: "\u{200E}WhatsApp", group: "Desktop 1"), WindowItem(id: 2, pid: 2, app: "Keynote", group: "Desktop 1")]
        v.installed = v.apps
        for t in ["vol wh", "o wh", "o a wh"] { v.text = t; precondition(v.appMatches?.count == 1, t) }
        v.text = "t wh"
        precondition(v.windowMatches?.map(\.id) == [1])
        // An app starting with "out" is filled in, not taken for "vol out".
        v.text = "vol outl"
        v.enter()
        precondition(v.text == "vol Outlook " && ran.isEmpty, "vol outl")
        // A capital is a name, even of a direction key, and keeps the fill picker going.
        v.text = ""
        v.fill = CGRect(x: 0, y: 0, width: 0.5, height: 1)
        v.text = "K"
        precondition(v.windowMatches?.map(\.id) == [2] && v.fill != nil, "K")
        v.fill = nil
        // Picking a desktop from a full-screen app, which has no desktop number.
        for (key, n) in [("l", 1), ("h", 3)] {
            let p = palette("d ")
            p.desktopInstant = { false }
            p.desktops = Desktops(ids: [10, 20, 30], currentID: 99)
            precondition(p.desktopKey(key) && p.desktopTarget == n, "full-screen d " + key)
        }
        // mo and ms name their own keys.
        let own = palette("mo ")
        own.pointerKeys = { "aswd" }
        precondition(own.argPlaceholder?.hasPrefix("a s w d  move") == true, "mo hint")
        // Commands without an argument refuse one.
        for a in Action.allCases where a.argHint == nil {
            precondition(Command.parse(a.defaultTrigger, d) != nil && Command.parse(a.defaultTrigger + " xyz", d) == nil, a.rawValue)
        }
        for t in ["o fi ", "o fo ", "o a "] { precondition(Command.parse(t, d) == nil, t) }
        precondition(Command.parse("o fi", d) == .open("fi"))
        // A second space after "se".
        v.text = "se  "
        precondition(v.arrowKey("l") && sent.last == .pressKeys(Command.selectKeys(.right)!), "se with two spaces")
        // Up and down aren't added to commands that only go sideways.
        for t in ["d", "mwd", "ts", "cpw", "cuw", "ds"] {
            v.text = t
            precondition(!v.typeDirection("j") && v.text == t, t + " + j")
        }
        // Shrinking stops at 100 points.
        let small = App.resized(CGRect(x: 0, y: 0, width: 105, height: 300), .resize(-1), bounds: CGRect(x: 0, y: 0, width: 1000, height: 1000), steps: ResizeSteps())!
        precondition(small.width == 100 && small.height < 300, "shrink")
        // "cl " reads the window once, also with nothing to label, and labels more than 81.
        var loads = 0
        let c = palette()
        c.loadHints = { loads += 1; return [] }
        for t in ["cl ", "cl a", "cl as"] { c.text = t }
        precondition(loads == 1, "cl loads")
        c.text = ""
        c.text = "cl "
        precondition(loads == 2, "cl reloads")
        let labels = Palette.labeled((0..<200).map { CGRect(x: CGFloat($0), y: 0, width: 1, height: 1) }).map(\.label)
        precondition(Set(labels).count == 200 && labels.allSatisfy { $0.count == 3 }, "cl labels")
        // Only words made of directions are shortened.
        for t in ["2000", "www.apple.com"] { precondition(Palette.spacedArrows(t) == t, t) }
        precondition(Palette.spacedArrows("mt hhh") == "mt h×3")
        // Arrows and corners still find their command after a space.
        for (t, id) in [("← ", "left"), ("kh ", "topLeft")] { precondition(palette(t).matches.map(\.id) == [id], t) }
        // Prereleases come before their release.
        precondition(!Updater.isNewer("0.9.0-beta.1", than: "0.9.0"), "beta")
        precondition(Updater.isNewer("0.9.0", than: "0.9.0-beta.1") && Updater.isNewer("0.9.0-beta.10", than: "0.9.0-beta.2")
                     && Updater.isNewer("0.9.0-beta.1", than: "0.8.0"), "beta order")
        func release(_ page: String, _ zip: String) -> Data {
            Data(#"{"tag_name":"v1.0.0","html_url":"\#(page)","assets":[{"name":"Normalcy-1.0.0.zip","browser_download_url":"\#(zip)"}]}"#.utf8)
        }
        let ours = "https://github.com/POSTTTT/Normalcy/releases/x"
        precondition(Updater.parse(release(ours, ours)) != nil)
        for bad in ["file:///Applications", "http://github.com/POSTTTT/Normalcy/x", "https://github.com/evil/Normalcy/x"] {
            precondition(Updater.parse(release(bad, ours)) == nil && Updater.parse(release(ours, bad)) == nil, bad)
        }
        // NEW API
        precondition(App.match("whats", in: ["Safari", "\u{200E}WhatsApp"]) == 1 && App.match("safari", in: ["Safari Technology Preview", "Safari"]) == 1)
        // Direction keys set one at a time swap instead of doubling up.
        var keys = d
        for (a, k) in [(Action.left, "j"), (.bottom, "K"), (.top, "i"), (.right, "l")] { keys = CommandDef.setDirection(a, to: k, in: keys) }
        precondition(keys == CommandDef.setDirections(["j", "k", "i", "l"], in: d))
        // vol's own keys work on Return too, and Shift's.
        precondition(Command.parse("vol ==", d, volumeKeys: "-=") == .volume(app: nil, .step(2)))
        precondition(Command.parse("vol l", d, volumeKeys: "all") == .volume(app: nil, .step(1)))
        v.volumeKeys = { "<>" }
        v.text = "vol"
        precondition(v.typeDirection(">") && sent.last == .volume(app: nil, .step(1)))
        // Shift+Return in the window grid asks to keep the bar.
        var kept: [Bool] = []
        v.pickWindow = { kept.append($1) }
        for c in [true, false] { v.text = "t key"; v.enter(continuing: c) }
        precondition(kept == [true, false])
        // The file search stops once no file is being looked for, or the bar closes (clearing the text).
        var searching = false
        v.searchFiles = { _, _, _ in searching = true }
        v.stopFileSearch = { searching = false }
        for t in ["o fi ", "o saf", ""] {
            v.text = "o fi r"
            precondition(searching)
            v.text = t
            precondition(!searching)
        }
        App.searchFiles("normalcy-selftest", folders: false) { _ in }
        App.searchFiles("normalcy-selftest", folders: true) { _ in }
        App.stopFileSearch()
        precondition(App.fileSearch == nil)
        // One app's volume: 0 keeps it muted, anything else unmutes, and steps reach exactly 0.
        var level = AppLevel()
        for _ in 0..<20 { level.apply(.step(-1)) }
        precondition(level.gain == 0)
        level.apply(.mute)
        level.apply(.step(-1))
        level.apply(.set(0))
        precondition(level.muted && level.heard == 0)
        level.apply(.step(1))
        precondition(!level.muted && level.heard == 0.05)
        // The fill picker's panel stays wide enough for the grid, and on screen.
        let mac = NSRect(x: 0, y: 0, width: 1440, height: 800)
        precondition(App.fillPanel(NSRect(x: 0, y: 0, width: 480, height: 800), in: mac).minX == 0)
        precondition(App.fillPanel(NSRect(x: 960, y: 0, width: 480, height: 800), in: mac) == NSRect(x: 840, y: 0, width: 600, height: 800))
        precondition(App.sameSize(CGSize(width: 480, height: 800), CGSize(width: 480.33, height: 800)) && !App.sameSize(.zero, CGSize(width: 2, height: 0)))
        precondition(App.mainMenu().items.map { $0.submenu?.title } == ["", "Edit", "Window"])
        let shortcuts = App.mainMenu().items.flatMap { $0.submenu?.items ?? [] }.map(\.keyEquivalent)
        precondition(Set(shortcuts) == ["z", "Z", "x", "c", "v", "a", "w", "m"])
        // Starting a second shortcut recorder ends the first, whose button can't stop the second.
        let store = Store.shared, one = UUID(), two = UUID()
        store.startRecording(one) { _ in }
        store.startRecording(two) { _ in }
        store.stopRecording(one)
        precondition(store.recorder == two)
        store.stopRecording(two)
        precondition(store.recorder == nil)
        // An update's folder goes, whether it worked or not.
        let fm = FileManager.default, tmp = fm.temporaryDirectory
        let dir = tmp.appendingPathComponent("NormalcySelftest-\(UUID().uuidString)"), from = dir.appendingPathComponent("new")
        try! fm.createDirectory(at: from, withIntermediateDirectories: true)
        try! Data("old".utf8).write(to: dir.appendingPathComponent("app"))
        try! Data("new".utf8).write(to: from.appendingPathComponent("app"))
        try! Updater.replace(dir.appendingPathComponent("app"), with: from.appendingPathComponent("app"))
        precondition(try! String(contentsOf: dir.appendingPathComponent("app"), encoding: .utf8) == "new" && !fm.fileExists(atPath: from.path))
        let zip = dir.appendingPathComponent("other.zip")
        try! Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-c", "-k", dir.appendingPathComponent("app").path, zip.path]).waitUntilExit()
        let folders = { Set(try! fm.contentsOfDirectory(atPath: tmp.path).filter { $0.hasPrefix("NormalcyUpdate-") }) }
        let before = folders()
        precondition((try? Updater.unpack(zip, Updater.Release(version: "1", zip: zip, page: zip))) == nil && folders() == before)
        try! fm.removeItem(at: dir)
        // Closing the bar drops a refocus still waiting from Shift+Return.
        _ = NSApplication.shared
        app.continuing = true
        app.scheduleRefocus(after: 60)
        app.hide()
        precondition(!app.continuing && app.pendingRefocus?.isCancelled == true)
        // Nor does the bar take focus back while a window is still being dragged or brought forward.
        app.pendingRefocus = nil
        app.dragging = true
        app.scheduleRefocus(after: 60)
        precondition(app.pendingRefocus == nil)
        app.dragging = false
        let raise = DispatchWorkItem {}
        app.pendingFocus = raise
        app.scheduleRefocus(after: 60)
        precondition(app.pendingRefocus == nil)
        app.hide()
        precondition(raise.isCancelled && app.pendingFocus == nil)
        // Nor while a window that Shift+Return placed hasn't landed; a closed bar waits for nothing.
        app.landing = true
        app.scheduleRefocus(after: 60)
        precondition(app.pendingRefocus?.isCancelled != false)
        app.hide()
        precondition(!app.landing)
        fillTest()
    }

    // Filling the space left beside a window that was placed.
    static func fillTest() {
        typealias Shown = [(id: CGWindowID, frame: CGRect)]
        let rect = { (x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) in CGRect(x: x, y: y, width: w, height: h) }
        let layout = { (a: Action) in Command.layoutRect(a)! }
        let mac = rect(0, 0, 1000, 800), left = rect(0, 0, 500, 800), right = rect(500, 0, 500, 800)

        // Front to back: a right half under a full-screen window isn't in the right half; over it, it is.
        let buried: Shown = [(1, left), (2, mac), (3, right)], above: Shown = [(1, left), (3, right), (2, mac)]
        precondition(!App.occupied(right, by: buried, taken: [1]) && App.occupied(right, by: above, taken: [1]))
        precondition(App.emptyArea([layout(.right)], in: mac, shown: buried, taken: [1]) == layout(.right))
        precondition(App.emptyArea([layout(.right)], in: mac, shown: above, taken: [1]) == nil)
        // One mostly covered by a small window in front doesn't count; a corner covered does.
        precondition(!App.occupied(right, by: [(4, rect(450, 0, 550, 500)), (3, right)], taken: []))
        precondition(App.occupied(right, by: [(4, rect(800, 600, 200, 200)), (3, right)], taken: []))
        // A window placed in this round never blocks an area, even one it's too big to stay out of.
        precondition(!App.occupied(right, by: [(1, right)], taken: [1]) && App.occupied(right, by: [(1, right)], taken: []))
        // Two quarters, side by side or stacked, fill a half together; one doesn't.
        precondition(App.occupied(right, by: [(5, rect(500, 0, 500, 396)), (6, rect(500, 404, 500, 396))], taken: []))
        precondition(!App.occupied(right, by: [(5, rect(500, 0, 500, 396))], taken: []))
        // A quarter placed beside a right half already there: the right quarters are taken by it.
        let tl = rect(0, 0, 500, 400), tr = rect(500, 0, 500, 400), bl = rect(0, 400, 500, 400)
        precondition(App.occupied(tr, by: [(1, tl), (2, right)], taken: [1]) && !App.occupied(bl, by: [(1, tl), (2, right)], taken: [1]))
        precondition(App.emptyArea(Command.fillAreas(layout(.topLeft)), in: mac, shown: [(1, tl), (2, right)], taken: [1]) == layout(.bottomLeft))
        // A full-screen window behind the quarter just placed still doesn't fill the rest.
        precondition(!App.occupied(tr, by: [(1, tl), (9, mac)], taken: [1]))
        // Left two thirds beside a right third just placed: both thirds it covers are taken.
        let twoThirds = rect(0, 0, 667, 800), third = rect(667, 0, 333, 800)
        precondition(App.occupied(rect(0, 0, 333, 800), by: [(1, third), (2, twoThirds)], taken: [1]))
        // Two windows stacked in the half, the front one over most of the one behind: together they fill it.
        precondition(App.occupied(right, by: [(5, rect(500, 0, 500, 700)), (6, rect(500, 300, 500, 500))], taken: []))
        // The placed window reaching past its area doesn't hide one already tiled there.
        precondition(App.occupied(right, by: [(1, rect(0, 0, 700, 800)), (2, right)], taken: [1]))
        // Hanging off the left of the screen isn't flush with it.
        precondition(App.areasLeft(beside: rect(-400, 0, 900, 800), in: mac).isEmpty)
        // A terminal 22 points short of a quarter is still that quarter.
        precondition(App.areasLeft(beside: rect(8, 8, 484, 370), in: mac).count == 3)
        // Cutting keeps the area and nothing of the hole.
        precondition(App.cut(mac, rect(100, 100, 200, 200)).map { $0.width * $0.height }.reduce(0, +) == 1000 * 800 - 200 * 200)
        precondition(App.cut(left, right) == [left] && App.cut(left, mac).isEmpty)

        // Tighter: macOS's margins are fine; 40% of the screen isn't a half, nor a third.
        precondition(App.fills(rect(508, 8, 484, 784), right))
        precondition(!App.fills(rect(600, 0, 400, 800), right) && !App.fills(rect(600, 0, 400, 800), rect(667, 0, 333, 800)))
        precondition(!App.fills(rect(0, 50, 1512, 949), rect(0, 0, 1280, 1050))) // seen on a 2560-wide screen
        precondition(!App.fills(rect(540, 0, 460, 800), right)) // covers enough, but an edge is off
        // A terminal 25-30 points short that tiled() accepts also fills its area.
        precondition(App.tiled(rect(500, 0, 500, 772), from: left, to: right) && App.fills(rect(500, 0, 500, 772), right))

        // An area a window was picked for is done with, also when the window didn't fit it.
        app.fillAreas = Command.fillAreas(layout(.topLeft))
        app.fillTaken = [1]
        let first = app.fillAreas[0]
        app.filled(first, with: 2)
        precondition(app.fillAreas.count == 2 && !app.fillAreas.contains(first) && app.fillTaken == [1, 2])
        app.fillAreas = []
        app.fillTaken = []

        // What a resized or moved window leaves: the named areas, or the rest of the screen.
        precondition(App.areasLeft(beside: left, in: mac) == [layout(.right)])
        precondition(App.areasLeft(beside: rect(8, 8, 484, 784), in: mac) == [layout(.right)])
        precondition(App.areasLeft(beside: rect(0, 0, 500, 400), in: mac).count == 3)
        precondition(App.areasLeft(beside: rect(0, 0, 600, 800), in: mac) == [rect(0.6, 0, 0.4, 1)])
        precondition(App.areasLeft(beside: rect(0, 300, 1000, 500), in: mac) == [rect(0, 0, 1, 0.375)])
        precondition(App.areasLeft(beside: rect(0, 25, 600, 800), in: rect(0, 25, 1000, 800)) == [rect(0.6, 0, 0.4, 1)])
        for f in [mac, rect(0, 0, 800, 800), rect(200, 100, 500, 500), rect(200, 0, 600, 800)] {
            precondition(App.areasLeft(beside: f, in: mac).isEmpty, "\(f)") // full, too little left, or free on two sides
        }

        // 25 points short of the screen isn't filled, unless macOS just put it there.
        let short = rect(0, 0, 1000, 775)
        precondition(!App.near(short, mac) && App.near(rect(8, 8, 984, 784), mac))
        precondition(!App.tiled(short, from: short, to: mac) && App.tiled(short, from: left, to: mac))
        precondition(!App.tiled(rect(0, 0, 1000, 700), from: left, to: mac))

        // A terminal in whole lines, or a window at its smallest, keeps to the edges it was sent to.
        let size = { (w: CGFloat, h: CGFloat) in CGSize(width: w, height: h) }
        let put = { (t: CGRect, before: CGSize, now: CGSize, fixed: Bool) in
            App.settled(t, before: before, actual: now, resizable: !fixed, bounds: mac)
        }
        precondition(put(right, size(700, 500), size(494, 788), false) == CGPoint(x: 500, y: 0))
        precondition(put(right, size(494, 788), size(494, 788), false) == CGPoint(x: 500, y: 0)) // sent there again
        precondition(put(left, size(700, 800), size(600, 800), false) == .zero)
        precondition(put(right, size(700, 800), size(600, 800), false) == CGPoint(x: 400, y: 0)) // kept on screen
        // One that can't be resized, or only says it can, is centered.
        precondition(put(left, size(400, 300), size(400, 300), true) == CGPoint(x: 50, y: 250))
        precondition(put(left, size(400, 300), size(400, 300), false) == CGPoint(x: 50, y: 250))
        // At its largest: the same place on the first move as on the next.
        precondition(put(left, size(300, 300), size(400, 600), false) == put(left, size(400, 600), size(400, 600), false))

        // Real windows only: no dialog, popover or status bubble, whatever its size.
        let window = kAXWindowRole, standard = kAXStandardWindowSubrole
        precondition(App.isStandard(role: window, subrole: standard, size: size(800, 600)))
        precondition(!App.isStandard(role: window, subrole: standard, size: size(178, 22)))
        for sub in [kAXDialogSubrole, kAXFloatingWindowSubrole, kAXSystemDialogSubrole] {
            precondition(!App.isStandard(role: window, subrole: sub, size: size(800, 600)), sub)
        }
        precondition(!App.isStandard(role: "AXPopover", subrole: nil, size: size(800, 600)))
        precondition(App.isStandard(role: window, subrole: nil, size: size(120, 100)) && !App.isStandard(role: window, subrole: nil, size: size(178, 22)))
        let ax: [CGWindowID: App.AXWindow] = [1: ("Docs", true), 2: ("Mail", true), 3: ("Find", false)]
        precondition([1, 2, 3, 4].filter { App.isListed($0, size(800, 600), in: ax) } == [1, 2]) // both windows of one app
        precondition(App.isListed(3, size(800, 600), in: [3: ("Open", false)])) // nothing but a dialog
        precondition(App.isListed(9, size(800, 600), in: nil) && !App.isListed(9, size(178, 22), in: nil)) // Accessibility couldn't say
        precondition(!App.isListed(9, size(800, 600), in: [:])) // an app with no windows: a closed one's leftover
        // Windows on screen come first, front to back; the others after, in the order listed.
        let info: [[String: Any]] = [5, 6, 7, 8].map { [kCGWindowNumber as String: CGWindowID($0)] }
        precondition(Snapshot.frontToBack(info, onScreen: [7, 5]).map { $0[kCGWindowNumber as String] as? CGWindowID } == [7, 5, 6, 8])

        // Which screen: the one with most of the window; none when it's on neither.
        let screens = [mac, rect(1000, 0, 2000, 1000)]
        precondition(App.mostOn(rect(700, 0, 800, 500), screens) == 1 && App.mostOn(rect(100, 0, 800, 500), screens) == 0)
        precondition(App.mostOn(rect(5000, 0, 100, 100), screens) == nil)
        let display = { (name: String, id: Int) -> [String: Any] in
            ["Display Identifier": name, "Spaces": [["type": 0, "ManagedSpaceID": id]], "Current Space": ["ManagedSpaceID": id]]
        }
        let two = [display("A", 1), display("B", 2)]
        precondition(Desktops.parse(two, display: "B").currentID == 2 && Desktops.parse(two).currentID == 1)
        precondition(Desktops.parse([display("Main", 1)], display: "B").currentID == 1) // all screens share its desktops

        // Every area offered after a layout has its name, thirds included; an odd one doesn't.
        let titles: [(Action, String)] = [
            (.left, "Fill Left Half"), (.right, "Fill Right Half"), (.top, "Fill Top Half"), (.bottom, "Fill Bottom Half"),
            (.leftThird, "Fill Left Third"), (.centerThird, "Fill Center Third"), (.rightThird, "Fill Right Third"),
            (.topLeft, "Fill Top Left Quarter"), (.topRight, "Fill Top Right Quarter"),
            (.bottomLeft, "Fill Bottom Left Quarter"), (.bottomRight, "Fill Bottom Right Quarter"),
        ]
        for (a, title) in titles { precondition(Command.fillTitle(layout(a)) == title, title) }
        for a in Action.allCases {
            for f in Command.layoutRect(a).map(Command.fillAreas) ?? [] {
                precondition(Command.fillTitle(f) != "Fill Remaining Space", "\(a)")
            }
        }
        precondition(Command.fillTitle(rect(0.6, 0, 0.4, 1)) == "Fill Remaining Space")
        precondition(Command.parse("h", CommandDef.defaults)?.placesWindow == true && Command.parse("re l", CommandDef.defaults)?.placesWindow == true)
        precondition(Command.parse("+", CommandDef.defaults)?.placesWindow == false)

        // In the picker the app's own "t" shortcut doesn't count: the bar only lists windows.
        let p = Palette()
        let own = CommandDef(id: "own", trigger: "t", name: "Own")
        p.defs = { [own] + CommandDef.defaults }
        p.volumeKeys = { "" }
        p.pointerKeys = { "" }
        var picked: [CGWindowID] = [], ran: [String] = []
        p.pickWindow = { w, _ in picked.append(w.id) }
        p.submit = { ran.append($0) }
        p.windows = [(1, "Safari", "Apple Docs"), (2, "Safari", "Hacker News"), (3, "Visual Studio Code", "docs.md")].map {
            WindowItem(id: $0.0, pid: $0.0 == 3 ? 8 : 7, app: $0.1, title: $0.2, group: "Desktop 1")
        }
        p.text = "t "
        precondition(p.windowMatches == nil) // the app's shortcut has "t" outside the picker
        p.text = ""
        p.fill = layout(.right)
        precondition(p.windowMatches?.map(\.id) == [1, 2, 3] && p.fillTitle == "Fill Right Half" && p.layoutPreview == layout(.right))
        precondition(p.text == "" && p.fillPick?.id == 1) // both Safari windows; the field holds only the name
        // Each word in the app's name or the title.
        for (typed, ids) in [("saf", [1, 2]), ("saf docs", [1]), ("docs", [1, 3]), ("code doc", [3]), ("h", [2]), (" saf", [1, 2]),
                             ("saf mail", [])] as [(String, [CGWindowID])] {
            p.text = typed
            precondition(p.windowMatches?.map(\.id) == ids && p.shownText == typed && p.fill != nil, typed)
        }
        p.enter()
        precondition(picked.isEmpty && ran.isEmpty && p.fill != nil) // no such window: nothing happens
        p.text = "saf"
        p.move(1)
        p.enter()
        precondition(picked == [2] && ran.isEmpty) // that very window, not the app's first
        p.text = ""
        precondition(p.fill != nil && p.typeDirection("l") && p.selected == 1 && p.text == "")
        // Ctrl+W and a leading space stay in the picker; nothing hidden to delete or desync.
        p.deleteWord()
        p.text = " "
        precondition(p.fill != nil && p.windowMatches?.count == 3)
        p.text = "saf docs"
        p.deleteWord()
        p.deleteWord()
        precondition(p.fill != nil && p.text == "")
        // Esc clears the name first, then asks to skip; the app decides what skipping does.
        var skipped = 0
        p.cancel = { skipped += 1 }
        p.text = "saf"
        p.escape()
        precondition(p.fill != nil && p.text == "" && skipped == 0)
        p.escape()
        precondition(skipped == 1)
        // A lone window: h j k l have nothing to move over, so they're typed as a name.
        p.windows = [p.windows[0]]
        precondition(!p.typeDirection("h") && p.typeDirection("→"))
    }
}
