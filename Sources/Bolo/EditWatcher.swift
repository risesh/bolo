import AppKit
import BoloCore

/// After a paste, watches that one field for up to a minute and reports how the text was edited.
@MainActor
final class EditWatcher {
    var onEdited: (_ original: String, _ edited: String) -> Void = { _, _ in }
    private var task: Task<Void, Never>?
    private var finish: (() -> Void)?

    func watch(_ inserted: String) {
        settle()
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let field = FocusedField.current(), let text = field.text else { return }
            let sel = field.selection
            guard let region = InsertedRegion(field: text, inserted: inserted, cursorUTF16: sel.map { $0.location + $0.length }) else { return }
            var latest = inserted
            self?.finish = { [weak self] in
                if latest != inserted { self?.onEdited(inserted, latest) }
            }
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                guard let now = FocusedField.current(), now.isSame(as: field), let t = now.text,
                      let current = region.current(in: t), !current.isEmpty else { break }
                latest = current
            }
            self?.settle()
        }
    }

    /// Ends the current watch and reports the last version seen.
    func settle() {
        task?.cancel()
        task = nil
        let f = finish
        finish = nil
        f?()
    }

    func stop() { task?.cancel(); task = nil; finish = nil }
}
