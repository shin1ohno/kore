import AppKit
import SwiftUI

struct AnswerView: View {
    @ObservedObject var model: ConversationModel
    @FocusState private var focused: Bool

    var body: some View {
        let conversation = model.conversation
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.raised.ui)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(conversation.exchanges) { exchange in
                            ExchangeView(exchange: exchange,
                                         act: exchange.id == conversation.exchanges.last?.id ? act : nil)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(16)
                }
                .onChange(of: conversation.exchanges.last?.answer) { _, _ in proxy.scrollTo("end") }
            }
            actions
            Divider().overlay(Theme.raised.ui)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(PanelBackground())
        .onExitCommand(perform: model.close)
    }

    private func act(_ action: Failure.Action) {
        switch action {
        case .send(let choice): model.sendAgain(choice)
        case .setAPIKey: model.setAPIKey()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let icon = model.icon {
                Image(nsImage: icon).resizable().frame(width: 28, height: 28)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(ContextFormatter.shortName(model.conversation.snapshot))
                    .font(.system(size: 14, weight: .bold)).lineLimit(1)
                Text(model.model.name).font(.system(size: 12)).foregroundStyle(Theme.muted.ui)
            }
            Spacer(minLength: 0)
            Button { model.pinned.toggle() } label: {
                Image(systemName: model.pinned ? "pin.fill" : "pin")
            }
            .buttonStyle(.plain).foregroundStyle(model.pinned ? Theme.lightBlue.ui : Theme.muted.ui)
            .accessibilityLabel(model.pinned ? "固定を外す" : "固定")
            .help(model.pinned ? "固定を外す" : "次に指しても残す")
            Button(action: model.close) { Image(systemName: "xmark") }
                .buttonStyle(.plain).foregroundStyle(Theme.muted.ui).accessibilityLabel("閉じる")
        }
        .padding(14)
    }

    @ViewBuilder private var actions: some View {
        if let last = model.conversation.exchanges.last {
            HStack(spacing: 8) {
                if !last.answer.isEmpty {
                    Button("コピー") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(last.answer, forType: .string)
                    }
                    .buttonStyle(KoreButtonStyle())
                }
                if last.state == .streaming {
                    Button("止める", action: model.stop).buttonStyle(KoreButtonStyle())
                } else {
                    ModelMenu(title: "モデルを変えて再回答", pick: model.retry)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            TextField("続けて聞く。別の場所は \(HotKeyPreference.load().display)", text: $model.draft)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.field.ui))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line.ui))
                .focused($focused)
                .onSubmit { model.send(model.draft) }
                .onAppear { focused = true }
            Button { model.send(model.draft) } label: { Image(systemName: "arrow.up") }
                .buttonStyle(KoreButtonStyle(prominent: true))
                .accessibilityLabel("送る")
                .disabled(model.conversation.isStreaming
                          || model.draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(14)
    }
}

struct ExchangeView: View {
    var exchange: Exchange
    /// Nil for earlier questions, which can no longer be asked again.
    var act: ((Failure.Action) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer(minLength: 40)
                Text(exchange.question)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.blue.ui))
                    .textSelection(.enabled)
            }
            if !exchange.answer.isEmpty {
                Text(Self.markdown(exchange.answer))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !exchange.notice.isEmpty { note(exchange.notice) }
            switch exchange.state {
            case .streaming: note(exchange.activity.isEmpty ? "書いています…" : exchange.activity)
            case .stopped: note("止めました。")
            case .refused: note("この依頼には答えられないと返されました。")
            case .failed(let failure): card(failure)
            case .done: EmptyView()
            }
        }
        .font(.system(size: 14))
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Theme.muted.ui).textSelection(.enabled)
    }

    private func card(_ failure: Failure) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(failure.title).fontWeight(.bold)
            Text(failure.message).foregroundStyle(Theme.muted.ui)
            if !failure.detail.isEmpty { note(failure.detail) }
            if let act {
                ForEach(Array(failure.actions.enumerated()), id: \.offset) { index, action in
                    Button { act(action) } label: {
                        Text(action.label(after: exchange.model)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KoreButtonStyle(prominent: index == 0))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line.ui))
    }

    /// Inline Markdown only; line breaks stay as the model wrote them.
    static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
