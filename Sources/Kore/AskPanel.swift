import AppKit
import SwiftUI

@MainActor
final class AskModel: ObservableObject {
    @Published var contextLines: [String] = []
    @Published var thumbnail: NSImage?
    @Published var question = ""
    @Published var answer = ""
    @Published var status = ""
    @Published var isStreaming = false

    func apply(_ chunk: AnswerChunk) {
        switch chunk {
        case .append(let t): answer += t
        case .replace(let t): answer = t
        case .notice(let n): status = n
        case .refused: status = "Claude はこの依頼に答えませんでした。"
        }
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct AskView: View {
    @ObservedObject var model: AskModel
    var send: () -> Void
    var cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Will be sent").font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.contextLines, id: \.self) { Text($0).font(.caption).lineLimit(3) }
            }
            if let img = model.thumbnail {
                Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(.secondary.opacity(0.4)))
            }
            TextField("Ask about this…", text: $model.question)
                .textFieldStyle(.roundedBorder)
                .onSubmit(send)
            HStack {
                Text(model.status).font(.caption).foregroundStyle(.red).lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true).help(model.status)
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Send", action: send).keyboardShortcut(.defaultAction)
                    .disabled(model.question.trimmingCharacters(in: .whitespaces).isEmpty || model.isStreaming)
            }
        }
        .padding(12)
        .frame(width: 380)
        .onExitCommand(perform: cancel)
    }
}

private struct AnswerView: View {
    @ObservedObject var model: AskModel
    var body: some View {
        ScrollView {
            Text(model.answer.isEmpty ? (model.isStreaming ? "…" : "") : model.answer)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .frame(minWidth: 380, minHeight: 160)
        .onExitCommand { NSApp.keyWindow?.orderOut(nil) }
    }
}

/// Input panel (shows exactly what will be sent) plus a separate streaming answer panel.
@MainActor
final class AskPanelController {
    let model = AskModel()
    var onSend: ((String) -> Void)?
    var onCancel: (() -> Void)?

    private var askPanel: NSPanel?
    private var answerPanel: NSPanel?

    func show(snapshot: ElementSnapshot, png: Data?) {
        model.contextLines = ContextFormatter.sentLines(snapshot, hasImage: png != nil)
        model.thumbnail = png.flatMap(NSImage.init(data:))
        model.question = ""
        model.answer = ""
        model.status = ""
        model.isStreaming = false
        answerPanel?.orderOut(nil)

        let host = NSHostingView(rootView: AskView(model: model,
            send: { [weak self] in self?.submit() },
            cancel: { [weak self] in self?.dismiss(); self?.onCancel?() }))
        let panel = KeyPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                             styleMask: [.titled, .closable, .fullSizeContentView, .utilityWindow],
                             backing: .buffered, defer: false)
        panel.title = "Kore"
        panel.level = .floating
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        let mouse = NSEvent.mouseLocation
        panel.setFrameOrigin(CGPoint(x: mouse.x + 12, y: mouse.y - panel.frame.height - 12))
        askPanel = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func submit() {
        let q = model.question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !model.isStreaming else { return }
        showAnswerPanel()
        onSend?(q)
    }

    private func showAnswerPanel() {
        if answerPanel == nil {
            let panel = KeyPanel(contentRect: CGRect(x: 0, y: 0, width: 420, height: 260),
                                 styleMask: [.titled, .closable, .resizable, .utilityWindow],
                                 backing: .buffered, defer: false)
            panel.title = "Kore answer"
            panel.level = .floating
            panel.contentView = NSHostingView(rootView: AnswerView(model: model))
            answerPanel = panel
        }
        if let ask = askPanel {
            answerPanel?.setFrameOrigin(CGPoint(x: ask.frame.minX, y: ask.frame.minY - 270))
        }
        answerPanel?.orderFrontRegardless()
    }

    func dismiss() {
        askPanel?.orderOut(nil)
        askPanel = nil
    }
}
