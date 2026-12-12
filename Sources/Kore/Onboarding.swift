import AppKit
import SwiftUI

/// The two permissions Kore needs, re-read while the window is open.
@MainActor
final class PermissionState: ObservableObject {
    @Published var screen: Bool
    @Published var accessibility: Bool

    init(screen: Bool, accessibility: Bool) {
        self.screen = screen
        self.accessibility = accessibility
    }

    static func current() -> PermissionState {
        PermissionState(screen: Capture.hasPermission(), accessibility: ElementProbe.isTrusted(prompt: false))
    }

    func refresh() {
        screen = Capture.hasPermission()
        accessibility = ElementProbe.isTrusted(prompt: false)
    }

    var allGranted: Bool { screen && accessibility }
}

struct OnboardingView: View {
    @ObservedObject var state: PermissionState
    var openSettings: () -> Void
    var relaunch: () -> Void
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(state.allGranted ? "準備できました" : "はじめに 2 つ許可してください")
                .font(.system(size: 16, weight: .bold))
            row(granted: state.screen, name: "画面収録", reason: "指した部分の画像を作るため")
            row(granted: state.accessibility, name: "アクセシビリティ", reason: "指した要素の名前と文字を読むため")
            if state.allGranted {
                Text("\(HotKeyPreference.load().display) で、画面の好きな場所を指して聞けます。")
                    .foregroundStyle(Theme.muted.ui)
                wide("閉じる", prominent: true, action: close)
            } else {
                wide("システム設定を開く", prominent: true, action: openSettings)
                if !state.screen {
                    wide("再起動して反映", prominent: false, action: relaunch)
                }
                Text("許可すると表示が変わります。画面収録は、再起動するまで反映されないことがあります。")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted.ui)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 14))
        .padding(20)
        .frame(width: 380)
        .foregroundStyle(.white)
        .background(Theme.panel.ui)
        .environment(\.colorScheme, .dark)
    }

    private func row(granted: Bool, name: String, reason: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 22))
                .foregroundStyle(granted ? Theme.lightBlue.ui : Theme.muted.ui)
                .accessibilityLabel(granted ? "許可済み" : "未許可")
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.semibold)
                Text(reason).font(.system(size: 12)).foregroundStyle(Theme.muted.ui)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised.ui.opacity(0.6)))
    }

    private func wide(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(KoreButtonStyle(prominent: prominent))
    }
}

/// Shows the permission window and polls once a second while it is open.
@MainActor
final class Onboarding: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var timer: Timer?
    private let state = PermissionState.current()

    func show() {
        state.refresh()
        if window == nil {
            let host = NSHostingView(rootView: OnboardingView(
                state: state,
                openSettings: { [weak self] in self?.openSettings() },
                relaunch: { Onboarding.relaunch() },
                close: { [weak self] in self?.window?.close() }))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.backgroundColor = Theme.panel
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.delegate = self
            window.center()
            self.window = window
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.refresh() }
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        window = nil
    }

    /// Asking first puts Kore in the list the user is about to see.
    private func openSettings() {
        let pane: String
        if !state.screen {
            Capture.requestPermission()
            pane = "Privacy_ScreenCapture"
        } else {
            _ = ElementProbe.isTrusted(prompt: true)
            pane = "Privacy_Accessibility"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens the app again after this process has exited, so the hotkey is free.
    private static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        guard (try? task.run()) != nil else { return }
        NSApp.terminate(nil)
    }
}
