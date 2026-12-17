import AppKit
import ScreenCaptureKit

// Private CoreGraphics API: the only way to list Spaces. Read-only, works with SIP on.
@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") private func CGSCopyManagedDisplaySpaces(_ cid: Int32) -> CFArray
@_silgen_name("CGSCopySpacesForWindows") private func CGSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ wids: CFArray) -> CFArray

struct Desktops: Equatable {
    var ids: [Int] = [] // space IDs of numbered desktops, in order
    var currentID: Int?

    var count: Int { ids.count }
    var current: Int? { currentID.flatMap { ids.firstIndex(of: $0) }.map { $0 + 1 } } // 1-based; nil on a full-screen app

    // The desktops of that screen: with "Displays have separate Spaces" on, each has its own.
    static func read(on screen: NSScreen? = nil) -> Desktops {
        let id = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        let uuid = id.flatMap { CGDisplayCreateUUIDFromDisplayID($0)?.takeRetainedValue() }.map { CFUUIDCreateString(nil, $0) as String }
        return parse(CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) as? [[String: Any]] ?? [], display: uuid)
    }

    // Every display's desktops. With "Displays have separate Spaces" off there's one entry.
    static func readAll() -> [Desktops] {
        let displays = CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) as? [[String: Any]] ?? []
        return displays.map { parse([$0]) }
    }

    // The spaces a window is on: one, or every desktop for a window on all of them.
    static func spaces(of id: CGWindowID) -> [Int] {
        CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [id] as CFArray) as? [Int] ?? []
    }

    // The first display when there's no such one: they all share its desktops, or none was named.
    static func parse(_ displays: [[String: Any]], display: String? = nil) -> Desktops {
        guard let d = displays.first(where: { display != nil && $0["Display Identifier"] as? String == display }) ?? displays.first,
              let spaces = d["Spaces"] as? [[String: Any]] else { return Desktops() }
        // type 0 = normal desktop; full-screen apps get their own space but no desktop number.
        let ids = spaces.filter { ($0["type"] as? Int) == 0 }.compactMap { $0["ManagedSpaceID"] as? Int }
        return Desktops(ids: ids, currentID: (d["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int)
    }
}

enum Wallpaper {
    // Light/dark HEIC wallpapers hold both images; apple_desktop:apr metadata says which index is which.
    // shortcut: time-of-day (solar) wallpapers fall back to their first image.
    static func load(_ url: URL, dark: Bool) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var index = 0
        if let meta = CGImageSourceCopyMetadataAtIndex(src, 0, nil),
           let tag = CGImageMetadataCopyTagWithPath(meta, nil, "apple_desktop:apr" as CFString),
           let b64 = CGImageMetadataTagCopyValue(tag) as? String,
           let data = Data(base64Encoded: b64),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let i = plist[dark ? "d" : "l"] as? Int, i < CGImageSourceGetCount(src) {
            index = i
        }
        // Decode at thumbnail size; wallpapers are up to 6K.
        let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(src, index, opts).map { NSImage(cgImage: $0, size: .zero) }
    }
}

enum Snapshot {
    // Thumbnail of the desktop currently on screen, minus the given windows (the bar and its
    // preview; Normalcy's Settings window stays in, it's a real window on that desktop).
    // Only the visible desktop can be captured, so other desktops show their last snapshot.
    // Needs Screen Recording permission; returns nil without it.
    // `bare` leaves out every app window too: just the wallpaper (and desktop icons), the
    // backdrop for rebuilt thumbnails of other desktops.
    @MainActor
    static func capture(excluding hidden: [NSWindow], bare: Bool = false) async -> NSImage? {
        guard CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
        else { return nil }
        // Window numbers read after the await: the bar may only just have appeared.
        let ids = Set(hidden.map { CGWindowID($0.windowNumber) })
        let skip = content.windows.filter { ids.contains($0.windowID) || (bare && $0.windowLayer == 0) }
        let config = SCStreamConfiguration()
        config.width = 480
        config.height = 480 * display.height / max(display.width, 1)
        config.showsCursor = false
        let filter = SCContentFilter(display: display, excludingWindows: skip)
        guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }

    typealias Window = (id: CGWindowID, frame: CGRect, onScreen: Bool, pid: pid_t, title: String)

    // Windows of regular, visible apps on every desktop, front to back, by space ID, plus any
    // windows named in `also` (Normalcy's Settings; Normalcy itself is a menu bar app). Frames
    // are global, top-left origin. Background services' windows are left out. Closed windows an
    // app keeps around are listed too (on screen: false) and look the same as windows on other
    // desktops; the caller tells them apart.
    // shortcut: minimized windows may still be listed on their desktop; filter via AX if it shows.
    static func windowsBySpace(also: Set<CGWindowID> = []) -> [Int: [Window]] {
        let shown = Set(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isHidden }.map(\.processIdentifier))
        let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        // .optionAll lists by window number, not stacking; only the on-screen list is front to back.
        // Windows on screen go first in that order, the rest (other desktops) after, as listed.
        let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let info = frontToBack(all, onScreen: onScreen.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        var out: [Int: [Window]] = [:]
        for w in info {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, shown.contains(pid) || also.contains(id),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: b), frame.width > 50, frame.height > 50 else { continue }
            let spaces = Desktops.spaces(of: id)
            let onScreen = w[kCGWindowIsOnscreen as String] as? Bool ?? false
            let title = w[kCGWindowName as String] as? String ?? "" // empty without Screen Recording
            for s in spaces { out[s, default: []].append((id, frame, onScreen, pid, title)) }
        }
        return out
    }

    // The window list reordered: those in `onScreen` first, in its order, then the rest as they were.
    static func frontToBack(_ info: [[String: Any]], onScreen: [CGWindowID]) -> [[String: Any]] {
        let rank = Dictionary(onScreen.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return info.enumerated().sorted { a, b in
            let ra = (a.element[kCGWindowNumber as String] as? CGWindowID).flatMap { rank[$0] } ?? Int.max
            let rb = (b.element[kCGWindowNumber as String] as? CGWindowID).flatMap { rank[$0] } ?? Int.max
            return (ra, a.offset) < (rb, b.offset)
        }.map(\.element)
    }

    // Stand-in thumbnail for a desktop that isn't on screen: the wallpaper with each of its
    // windows drawn where it sits (a plain box when a window can't be captured).
    @MainActor
    static func compose(_ windows: [Window], wallpaper: NSImage?) async -> NSImage? {
        guard let screen = NSScreen.screens.first?.frame else { return nil }
        let size = CGSize(width: 480, height: 480 * screen.height / screen.width)
        let s = size.width / screen.width
        let content = CGPreflightScreenCaptureAccess()
            ? try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) : nil
        var images: [CGImage?] = []
        for w in windows {
            var img: CGImage?
            if let sw = content?.windows.first(where: { $0.windowID == w.id }) {
                let c = SCStreamConfiguration()
                c.width = max(Int(w.frame.width * s * 2), 1)
                c.height = max(Int(w.frame.height * s * 2), 1)
                c.showsCursor = false
                img = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: sw), configuration: c)
            }
            images.append(img)
        }
        return NSImage(size: size, flipped: true) { rect in
            wallpaper?.draw(in: rect, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
            for (w, img) in zip(windows, images).reversed() { // back to front
                let r = CGRect(x: w.frame.minX * s, y: w.frame.minY * s, width: w.frame.width * s, height: w.frame.height * s)
                if let img {
                    NSImage(cgImage: img, size: .zero).draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                } else {
                    NSColor.windowBackgroundColor.setFill()
                    NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3).fill()
                }
            }
            return true
        }
    }

    // Pictures of these windows, on any desktop, handed over one by one as they're taken.
    // Needs Screen Recording permission; hands over nothing without it.
    @MainActor
    static func windows(_ ids: [CGWindowID], width: Int = 360, each: (CGWindowID, NSImage) -> Void) async {
        guard !ids.isEmpty, CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
        for id in ids {
            guard let w = content.windows.first(where: { $0.windowID == id }) else { continue }
            let c = SCStreamConfiguration()
            c.width = width
            c.height = max(Int(CGFloat(width) * w.frame.height / max(w.frame.width, 1)), 1)
            c.showsCursor = false
            if let cg = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: c) {
                each(id, NSImage(cgImage: cg, size: .zero))
            }
        }
    }
}
