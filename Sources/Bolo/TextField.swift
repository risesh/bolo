import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Reads the text field that currently has focus, through Accessibility.
struct FocusedField {
    let element: AXUIElement

    static func current() -> FocusedField? {
        guard AXIsProcessTrusted() else { return nil }
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.3)
        guard let v = copy(sys, kAXFocusedUIElementAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        let el = v as! AXUIElement
        AXUIElementSetMessagingTimeout(el, 0.3)
        return FocusedField(element: el)
    }

    private static func copy(_ e: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? v : nil
    }

    var isPassword: Bool { Self.copy(element, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole }

    /// Nil for password fields and very large documents.
    var text: String? {
        guard !isPassword else { return nil }
        if let n = Self.copy(element, kAXNumberOfCharactersAttribute) as? Int, n > 100_000 { return nil }
        guard let s = Self.copy(element, kAXValueAttribute) as? String, s.utf16.count <= 100_000 else { return nil }
        return s
    }

    var selection: CFRange? {
        guard let v = Self.copy(element, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var r = CFRange()
        return AXValueGetValue(v as! AXValue, .cfRange, &r) ? r : nil
    }

    func isSame(as other: FocusedField) -> Bool { CFEqual(element, other.element) }

    /// True when dictated text would run into the word before the cursor.
    var needsLeadingSpace: Bool {
        guard let r = selection, r.location > 0, let t = text else { return false }
        let ns = t as NSString
        guard r.location <= ns.length else { return false }
        let before = ns.substring(with: ns.rangeOfComposedCharacterSequence(at: r.location - 1))
        guard let c = before.first else { return false }
        return c.isLetter || c.isNumber || ".,!?;:)\"”’".contains(c)
    }
}

@MainActor
enum Paster {
    enum Result { case pasted, copied(String), blocked }

    /// Copies for the user to paste, on this Mac only.
    static func copy(_ text: String) {
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func paste(_ text: String, into app: NSRunningApplication?) -> Result {
        if FocusedField.current()?.isPassword == true { return .blocked }
        let pb = NSPasteboard.general
        func copyOnly(_ why: String) -> Result {
            copy(text)
            return .copied(why)
        }
        guard AXIsProcessTrusted() else { return copyOnly("Copied. Press ⌘V to paste") }
        if IsSecureEventInputEnabled() { return copyOnly("Copied. This app blocks auto-paste") }
        if let app, NSWorkspace.shared.frontmostApplication != app { return copyOnly("You switched apps, so it's copied") }

        let saved = (pb.pasteboardItems ?? []).map { item in
            item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }
        }
        // Host-only keeps dictation out of Universal Clipboard, which would send it to other devices.
        pb.prepareForNewContents(with: .currentHostOnly)
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to keep this.
        item.setString("", forType: .init("org.nspasteboard.TransientType"))
        item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        pb.writeObjects([item])
        let ours = pb.changeCount

        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            guard pb.changeCount == ours else { return }
            pb.clearContents()
            pb.writeObjects(saved.filter { !$0.isEmpty }.map { types in
                let i = NSPasteboardItem()
                types.forEach { i.setData($0.1, forType: $0.0) }
                return i
            })
        }
        return .pasted
    }
}
