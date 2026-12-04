//
//  TrackSelection.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/4/26.
//

import AppKit
import SwiftUI

/// The selected rows of a track list (DESIGN.md → Library and playlist management):
/// click selects one, ⌘-click adds or removes one, ⇧-click selects a range, the arrow
/// keys move (⇧ extends), ⌘A selects all. Rows are named by a key that's unique in the list.
struct TrackSelection: Equatable {
    private(set) var keys: Set<String> = []
    /// Where ⇧-click and ⇧-arrow ranges start.
    private var anchor: String?
    /// The row the arrow keys move from (the last one clicked or reached).
    private(set) var cursor: String?

    var isEmpty: Bool { keys.isEmpty }
    var count: Int { keys.count }
    func contains(_ key: String) -> Bool { keys.contains(key) }

    /// A click on a row, with the modifier keys held at the time.
    mutating func click(_ key: String, in order: [String]) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if keys.contains(key) { keys.remove(key) } else { keys.insert(key) }
            anchor = key
        } else if flags.contains(.shift), let anchor, let range = range(from: anchor, to: key, in: order) {
            keys = range
        } else {
            keys = [key]
            anchor = key
        }
        cursor = key
    }

    /// Moves one row up (-1) or down (+1); returns the row reached, to scroll to.
    mutating func move(by step: Int, extending: Bool, in order: [String]) -> String? {
        guard !order.isEmpty else { return nil }
        let from = cursor.flatMap { order.firstIndex(of: $0) }
        let index = from.map { min(max($0 + step, 0), order.count - 1) } ?? (step > 0 ? 0 : order.count - 1)
        let key = order[index]
        if extending, let anchor, let range = range(from: anchor, to: key, in: order) {
            keys = range
        } else {
            keys = [key]
            anchor = key
        }
        cursor = key
        return key
    }

    mutating func selectAll(_ order: [String]) {
        keys = Set(order)
        anchor = order.first
        cursor = order.last
    }

    /// Drops keys no longer in the list (after removing or reloading).
    mutating func keep(_ order: [String]) {
        let present = Set(order)
        keys.formIntersection(present)
        if let a = anchor, !present.contains(a) { anchor = nil }
        if let c = cursor, !present.contains(c) { cursor = nil }
    }

    /// The selected keys in list order.
    func ordered(_ order: [String]) -> [String] { order.filter(keys.contains) }

    private func range(from a: String, to b: String, in order: [String]) -> Set<String>? {
        guard let i = order.firstIndex(of: a), let j = order.firstIndex(of: b) else { return nil }
        return Set(order[min(i, j)...max(i, j)])
    }
}

/// The arrow keys, Return and ⌘A for a track list while its window is in front and
/// nothing's being typed (Search keeps them for text).
struct TrackListKeys: ViewModifier {
    var isEnabled = true
    /// -1 or +1, and whether ⇧ is held.
    let onMove: (Int, Bool) -> Void
    let onReturn: () -> Void
    let onSelectAll: () -> Void

    @State private var box = Box()

    final class Box {
        weak var window: NSWindow?
        var monitor: Any?
        var handle: (NSEvent) -> Bool = { _ in false }
    }

    func body(content: Content) -> some View {
        // Refreshed on every update, so the monitor always calls the current page.
        box.handle = { event in
            guard isEnabled else { return false }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            switch event.keyCode {
            case 125, 126 where flags.subtracting([.shift, .numericPad, .function]).isEmpty: // down, up
                onMove(event.keyCode == 125 ? 1 : -1, flags.contains(.shift))
            case 36, 76 where flags.isEmpty: // Return, Enter
                onReturn()
            case 0 where flags == .command: // ⌘A
                onSelectAll()
            default:
                return false
            }
            return true
        }
        return content
            .background(WindowReader { box.window = $0 })
            .onAppear {
                guard box.monitor == nil else { return }
                let box = box
                box.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard let window = box.window, event.window === window, window.isKeyWindow,
                          window.attachedSheet == nil else { return event }
                    if let editor = window.firstResponder as? NSTextView, editor.isEditable { return event }
                    return box.handle(event) ? nil : event
                }
            }
            .onDisappear {
                if let monitor = box.monitor { NSEvent.removeMonitor(monitor) }
                box.monitor = nil
            }
    }
}

/// Hands back the window a view is in.
private struct WindowReader: NSViewRepresentable {
    let found: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { found(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { found(view.window) }
    }
}
