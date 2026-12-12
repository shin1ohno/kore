import SwiftUI

struct KoreButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: prominent ? .bold : .regular))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 10).fill(prominent ? Theme.blue.ui : .clear))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(prominent ? .clear : Theme.line.ui))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct PanelBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .background(DragHandle())
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.panel.ui))
            .environment(\.colorScheme, .dark)
    }
}

struct AskView: View {
    @ObservedObject var model: ConversationModel
    @State private var showsPayload = false
    @FocusState private var focused: Bool

    static let prompts = ["要約して", "次にやることは？", "英語にして"]

    var body: some View {
        let snapshot = model.conversation.snapshot
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if let image = model.thumbnail {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(maxWidth: 96, maxHeight: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(ContextFormatter.shortName(snapshot)).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text("\(snapshot.appName)の\(ContextFormatter.roleName(snapshot.role))")
                        .font(.system(size: 12)).foregroundStyle(Theme.muted.ui).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button(action: model.close) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted.ui).accessibilityLabel("閉じる")
            }
            TextField("これについて聞く", text: $model.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.field.ui))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.lightBlue.ui, lineWidth: 2))
                .focused($focused)
                .onSubmit { model.send(model.draft) }
            HStack(spacing: 8) {
                ForEach(Self.prompts, id: \.self) { prompt in
                    Button(prompt) { model.send(prompt) }.buttonStyle(KoreButtonStyle())
                }
            }
            Divider().overlay(Theme.raised.ui)
            HStack(spacing: 12) {
                ModelMenu(title: model.model.name) { model.model = $0 }
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.model.sendNotice(hasImage: model.hasImage))
                        .font(.system(size: 12)).foregroundStyle(Theme.muted.ui)
                    Button("送る内容を見る") { showsPayload.toggle() }
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.lightBlue.ui)
                        .popover(isPresented: $showsPayload) { PayloadView(model: model) }
                }
                Spacer(minLength: 0)
                Button("聞く ↵") { model.send(model.draft) }
                    .buttonStyle(KoreButtonStyle(prominent: true))
                    .disabled(model.draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(14)
        .frame(width: 560)
        .modifier(PanelBackground())
        .onAppear { focused = true }
        .onExitCommand(perform: model.close)
    }
}

/// Picks a model; each entry says where the content goes.
struct ModelMenu: View {
    var title: String
    var pick: (ModelChoice) -> Void

    var body: some View {
        Menu {
            ForEach(ModelChoice.available, id: \.self) { choice in
                Button("\(choice.name)（\(choice.destination)）") { pick(choice) }
            }
        } label: {
            Text(title)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

struct PayloadView: View {
    @ObservedObject var model: ConversationModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("送る内容").font(.system(size: 13, weight: .bold))
            ScrollView {
                Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 6) {
                    ForEach(ContextFormatter.previewRows(model.conversation.snapshot, hasImage: model.hasImage),
                            id: \.label) { row in
                        GridRow {
                            Text(row.label).foregroundStyle(.secondary)
                            Text(row.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .font(.system(size: 12))
            }
            .frame(maxHeight: 240)
        }
        .padding(14)
        .frame(width: 320)
    }
}
