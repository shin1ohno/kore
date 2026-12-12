# Kore

A macOS menu-bar app for asking Claude about whatever is on your screen.

1. Press the global hotkey (default Option+Space). A transparent overlay outlines the accessibility element under the cursor and labels it "App / element".
2. Click to confirm (Esc cancels).
3. A small panel next to the element takes your question; 「送る内容を見る」 shows exactly what will be sent. ↑ and ↓ move to the parent or child element before you click.
4. The answer streams into a panel beside the element, where you can ask follow-ups, pin it, or re-answer with another model.

Password fields (`AXSecureTextField`) are never highlighted, read or sent.

## Build

Requires macOS 14+ and Xcode / Swift 5.9+.

```
swift build
swift test
scripts/bundle.sh        # produces dist/Kore.app (ad-hoc signed, LSUIElement)
```

From another host, `scripts/remote-build.sh <host>` rsyncs the tree to `~/ManagedProjects/kore` on that Mac over ssh and runs `swift build` and `swift test` there.

## Permissions

Approve these by hand on first use (System Settings > Privacy & Security):

- Accessibility: reads the element under the cursor.
- Screen Recording: captures the element's image.

Kore opens a window at launch while either one is missing; the menu item 「許可を確認」 reopens it. Screen Recording may only take effect after a restart (「再起動して反映」).

## API key

Kore reads the key from the macOS Keychain (menu: 「API キー…」, service `be.ohno.kore`). The environment variable `ANTHROPIC_API_KEY` is a development fallback. The key is only sent to `api.anthropic.com`.

The model defaults to `claude-sonnet-5-5`; the menu (the 「これ」 status item) can switch to `claude-opus-5-5`. 「ホットキーを変える…」 changes the shortcut.

## Apple models

On macOS 27.2 or later the model list also offers Apple's Foundation Models:

- **Apple オンデバイス**: runs on this Mac; the screenshot and text never leave it; no API key. Needs Apple Intelligence turned on.
- **Apple Private Cloud Compute**: the screenshot and text are sent to Apple. It can report "unavailable" (for example `systemNotReady`) or fail at request time depending on the Mac.

Both receive the element screenshot. If a request with the image fails, Kore retries with text only and says so in the status line. `AppleClientLiveTests` exercises the real on-device model: `KORE_LIVE_APPLE=1 swift test --filter AppleClientLiveTests`. Building needs the Xcode 27 SDK.

## Layout

Pure logic (no AppKit, covered by `swift test`): `SecureFieldRule`, `ContextFormatter`, `RequestBuilder`, `SSEParser`, `ElementSnapshot`, `ElementNode`, `Conversation`, `PanelPlacement`, `HotKeyPreference`, `Failure`, `ModelChoice`, `Deltas`. UI and system glue: `App`, `HotKey`, `PointerOverlay`, `ElementProbe`, `Capture`, `AskView`, `AnswerView`, `ConversationController`, `Onboarding`, `HotKeyRecorder`, `ClaudeClient`, `AppleClient`, `Keychain`.
