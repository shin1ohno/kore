# Kore

A macOS menu-bar app for asking Claude about whatever is on your screen.

1. Press the global hotkey (default Option+Space). A transparent overlay outlines the accessibility element under the cursor and labels it "App / element".
2. Click to confirm (Esc cancels).
3. A small panel shows exactly what will be sent (element name, value, selected text, image thumbnail). Type a question and press Return.
4. The answer streams into a separate panel.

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

The menu item "Check Permissions" re-triggers the prompts.

## API key

Kore reads the key from the macOS Keychain (menu: "Set API Key…", service `be.ohno.kore`). The environment variable `ANTHROPIC_API_KEY` is a development fallback. The key is only sent to `api.anthropic.com`.

The model defaults to `claude-sonnet-5-5`; the menu can switch to `claude-opus-5-5`.

## Layout

Pure logic (no AppKit, covered by `swift test`): `SecureFieldRule`, `ContextFormatter`, `RequestBuilder`, `SSEParser`, `ElementSnapshot`, `ModelChoice`. UI and system glue: `App`, `HotKey`, `PointerOverlay`, `ElementProbe`, `Capture`, `AskPanel`, `ClaudeClient`, `Keychain`.
