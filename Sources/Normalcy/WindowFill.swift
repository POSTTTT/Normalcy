import AppKit
import ApplicationServices

// After a window is placed, the bar offers the windows that can fill what is left of the screen.
extension App {
    // Puts the window in that layout on that screen, through macOS's own tiling when it has the
    // layout and the window is in front, so it gets macOS's margins and tile memory. landed gets
    // the window once it has stopped moving, nil if it closed meanwhile.
    func tile(_ f: CGRect, _ w: AXUIElement, on screen: NSScreen?, landed: @escaping (AXUIElement?) -> Void) {
        let before = axFrame(w)
        let direct = {
            self.place(f, window: w, on: screen)
            self.whenSettled(w) { landed(self.axFrame(w) == nil ? nil : w) }
        }
        // The menu tiles the window in front on its own screen, so not when that's a panel or
        // dialog over `w`, or `w` is going to another screen.
        guard Self.screen(of: before) == screen, let front = frontWindow(), CFEqual(front, w), macTile(f) else { return direct() }
        // macOS's own tiling sometimes leaves the window where it was, e.g. once it was resized
        // by hand since it last tiled, or stops it mid-way; then put it there directly.
        whenSettled(w) {
            guard let b = Self.bounds(of: screen), let now = self.axFrame(w) else { return landed(nil) }
            if Self.tiled(now, from: before, to: Self.frame(f, in: b)) { landed(w) } else { direct() }
        }
    }

    // The window `cmd` placed has landed (nil: there was none to place). Where it was sent, or else
    // where it is now, says what's left to fill.
    func fillAfter(_ cmd: Command, placed: AXUIElement?, round: Int, keepBar: Bool = false) {
        guard round == fillRound else { return } // the bar has moved on since
        fillKeepsBar = keepBar
        let frame = placed.flatMap(axFrame)
        fillScreen = Self.screen(of: frame)
        fillTaken = Set([placed.flatMap(Self.windowID)].compactMap { $0 })
        fillAreas = switch cmd {
        case .layout(let f) where placed != nil: Command.fillAreas(f)
        case .tabToWindow(let f?) where placed != nil: Command.fillAreas(f)
        default: frame.flatMap { f in Self.bounds(of: fillScreen).map { Self.areasLeft(beside: f, in: $0) } } ?? []
        }
        offerFill(round)
    }

    // A window was picked for that area. It's done with even when the window couldn't get small
    // enough to fit it, or the picker would offer the same area again and again.
    func filled(_ area: CGRect, with id: CGWindowID) {
        fillAreas.removeAll { $0 == area }
        fillTaken.insert(id)
    }

    // The bar again, as a list of only the other windows on this desktop, for the first area
    // left with no window in it; picking one puts it there. Nothing to pick, or every area
    // already has a window: stays closed.
    func offerFill(_ round: Int) {
        guard round == fillRound else { return } // the bar was opened since: too late to offer
        // Something was typed in the bar after Shift+Enter: the same.
        guard !panel.isVisible || palette.text.isEmpty else { return endFill() }
        let desks = Desktops.read(on: fillScreen)
        guard !fillAreas.isEmpty, let screen = fillScreen, let bounds = Self.bounds(of: screen),
              let area = Self.emptyArea(fillAreas, in: bounds, shown: visibleWindows().map { ($0.id, $0.frame) }, taken: fillTaken)
        else { return endFill() }
        let here = windowItems(desks).filter { $0.space == desks.currentID && !fillTaken.contains($0.id) }
        guard !here.isEmpty else { return endFill() }
        show(fill: area, offering: here)
        // The one highlighted first is drawn over the area, so it's asked for first.
        if Store.shared.windowPreviews { palette.loadShots(here.map(\.id)) }
    }

    // Nothing (more) to fill. After Shift+Enter: on to the next command.
    func endFill() {
        guard fillKeepsBar else { return }
        if panel.isVisible { refocus() } else { show() }
    }

    // What a window leaves of the screen, when it wasn't sent to a layout: beside a half, third or
    // quarter, the same areas as after that command; beside another window along the whole of one
    // side, the rest, if it's at least a quarter of the screen.
    static func areasLeft(beside w: CGRect, in b: CGRect) -> [CGRect] {
        let named = { (r: CGRect) in Command.fillNames.first { near(r, frame($0.rect, in: b), within: edgeGap) }?.rect }
        if let f = named(w) { return Command.fillAreas(f) }
        let left = w.minX - b.minX, right = b.maxX - w.maxX, above = w.minY - b.minY, below = b.maxY - w.maxY
        // Against that edge, not hanging off the screen past it.
        let flush = { (gap: CGFloat) in abs(gap) <= edgeGap }, wide = b.width / 4, tall = b.height / 4
        let rest: CGRect
        switch (flush(left), flush(right), flush(above), flush(below)) {
        case (true, false, true, true) where right >= wide: rest = CGRect(x: w.maxX, y: b.minY, width: right, height: b.height)
        case (false, true, true, true) where left >= wide: rest = CGRect(x: b.minX, y: b.minY, width: left, height: b.height)
        case (true, true, true, false) where below >= tall: rest = CGRect(x: b.minX, y: w.maxY, width: b.width, height: below)
        case (true, true, false, true) where above >= tall: rest = CGRect(x: b.minX, y: b.minY, width: b.width, height: above)
        default: return []
        }
        return [named(rest) ?? CGRect(x: (rest.minX - b.minX) / b.width, y: (rest.minY - b.minY) / b.height,
                                      width: rest.width / b.width, height: rest.height / b.height)]
    }

    // The first of those areas (fractions of the bounds) with nothing in it yet.
    static func emptyArea(_ areas: [CGRect], in bounds: CGRect, shown: [(id: CGWindowID, frame: CGRect)], taken: Set<CGWindowID>) -> CGRect? {
        areas.first { !occupied(frame($0, in: bounds), by: shown, taken: taken) }
    }

    // Whether windows you can see already fill the area: one of them, or several together.
    // `shown` is front to back, so only the part of each not under those in front counts. The
    // ones placed in this round don't count, and don't hide others: they may reach past their area.
    // A window counts toward the area when it's inside it, or when it's beside the windows placed
    // (a half next to the quarter just placed), not behind them like a big window would be.
    static func occupied(_ area: CGRect, by shown: [(id: CGWindowID, frame: CGRect)], taken: Set<CGWindowID>) -> Bool {
        let size = { (r: CGRect) in r.width * r.height }
        let placed = shown.filter { taken.contains($0.id) }.map { $0.frame.insetBy(dx: edgeGap, dy: edgeGap) }
        var front: [CGRect] = [], covered: CGFloat = 0, box = CGRect.null
        for w in shown where !taken.contains(w.id) {
            let part = w.frame.intersection(area)
            defer { front.append(w.frame) }
            guard !part.isEmpty else { continue }
            let seen = front.reduce([part]) { left, f in left.flatMap { cut($0, f) } }.map(size).reduce(0, +)
            if seen >= size(part) / 2, fills(w.frame, area) { return true }
            let inside = area.insetBy(dx: -edgeGap, dy: -edgeGap).contains(w.frame)
            let beside = !placed.isEmpty && !placed.contains { $0.intersects(w.frame) }
            if inside || beside { covered += seen; box = box.union(part) }
        }
        return covered >= 0.88 * size(area) && near(box, area, within: edgeGap)
    }

    // What's left of a rectangle once another is cut out of it: up to four pieces.
    static func cut(_ r: CGRect, _ hole: CGRect) -> [CGRect] {
        let h = r.intersection(hole)
        guard !h.isEmpty else { return [r] }
        return [CGRect(x: r.minX, y: r.minY, width: r.width, height: h.minY - r.minY),
                CGRect(x: r.minX, y: h.maxY, width: r.width, height: r.maxY - h.maxY),
                CGRect(x: r.minX, y: h.minY, width: h.minX - r.minX, height: h.height),
                CGRect(x: h.maxX, y: h.minY, width: r.maxX - h.maxX, height: h.height)].filter { !$0.isEmpty }
    }

    // Centered on the area but never narrower than the window grid needs, so over a third of the
    // screen it reaches past the area's sides, kept on screen.
    static func fillPanel(_ area: NSRect, in screen: NSRect) -> NSRect {
        let w = min(600, screen.width)
        return NSRect(x: min(max(area.midX - w / 2, screen.minX), screen.maxX - w), y: area.minY, width: w, height: area.height)
    }

    // How far a window's edge may be from the edge it was put on: macOS's margin between tiled
    // windows, plus the part of a line a terminal can't use. The one tolerance for tiled, fills,
    // occupied and areasLeft, so a window one takes as in place, the others do too.
    static let edgeGap: CGFloat = 30

    // A window fills that area: it covers nearly all of it and little else, edge to edge, so a big
    // window behind doesn't count, and one taking only part of it (a third in a half, or a half
    // resized to 40%) leaves it to offer.
    static func fills(_ w: CGRect, _ area: CGRect) -> Bool {
        let i = w.intersection(area), size = { (r: CGRect) in r.isNull ? 0 : r.width * r.height }
        return near(w, area, within: edgeGap) && size(i) >= 0.88 * size(area) && size(i) >= 0.88 * size(w)
    }
}
