# 署名の準備（step by step）

Kore のリリース（`.github/workflows/release.yml`）に必要なのは **Developer ID** 側だけです。
macOS 版 Kore は TestFlight に出せません（App Sandbox が必須で、アクセシビリティ API が使えなくなるため。`release.md` 参照）。

作業する Mac は **mini**（個人用）にします。仕事用の Mac に個人の署名鍵を置かないためです。
必要な権限は Apple Developer Program の Account Holder（team `AL9567565U`）です。

## 1. Developer ID Application 証明書を作る（mini）

1. Xcode を開き、Settings → Accounts で Apple ID にサインインします。
2. チーム `AL9567565U` を選び、「Manage Certificates…」を開きます。
3. 左下の「+」→「Developer ID Application」を選びます。秘密鍵は mini のログインキーチェーンに作られます。
4. 確認します。`Developer ID Application: …(AL9567565U)` の行が出れば成功です。

   ```
   security find-identity -v -p codesigning
   ```

## 2. `.p12` に書き出す（mini）

1. 「キーチェーンアクセス」→ ログイン → 「自分の証明書」を開きます。
2. `Developer ID Application: …` を右クリック → 「書き出す…」→ 形式は `.p12`、ファイル名は `~/Downloads/kore-devid.p12` にします。
3. 空でないパスワードを付け、パスワードマネージャーに保存します。

## 3. App Store Connect の API キーを用意する（公証用）

1. App Store Connect → ユーザとアクセス → 統合 → App Store Connect API → チームキー を開きます。
2. 「+」で名前 `kore-notary`、ロール「Developer」で作成します。公証に必要なロールは Apple の文書に無いので、初回の run で失敗したら「App Manager」で作り直します。
3. `.p8` をダウンロードします（**1 回しかダウンロードできません**）。`~/Downloads/AuthKey_<KEYID>.p8` になります。
4. 画面の **キー ID** と **Issuer ID** を控えます。

yebisu のキーの `.p8` が手元にあれば、そのキーを使い回せます（GitHub の secret からは読み出せません）。

## 4. GitHub の environment を作る（ブラウザ）

1. <https://github.com/shin1ohno/kore/settings/environments> → 「New environment」→ 名前 `release`。
2. 「Required reviewers」にチェックを入れ、`shin1ohno` を追加して保存します。
3. 「Deployment branches and tags」→「Selected branches and tags」→ `main` を追加します。

## 5. secrets を 6 つ登録する（mini のターミナル）

`gh auth status` でログインを確認してから実行します。`<KEYID>` は手順 3 の値に置き換えます。

```
base64 -i ~/Downloads/kore-devid.p12 | gh secret set DEVELOPER_ID_P12_BASE64 --env release -R shin1ohno/kore
gh secret set DEVELOPER_ID_P12_PASSWORD --env release -R shin1ohno/kore
gh secret set ASC_KEY_P8 --env release -R shin1ohno/kore < ~/Downloads/AuthKey_<KEYID>.p8
gh secret set ASC_KEY_ID --env release -R shin1ohno/kore
gh secret set ASC_ISSUER_ID --env release -R shin1ohno/kore
gh secret set APPLE_TEAM_ID --env release -R shin1ohno/kore --body AL9567565U
```

値を指定していない行は、実行すると入力を求められます。

6 件あることを確認します。

```
gh secret list --env release -R shin1ohno/kore
```

`.p12` と `.p8` をパスワードマネージャーに保管したら、`~/Downloads` の 2 ファイルを削除します。

## 6. 初回リリース

1. PR #1 → #2 → #3 の順に Web UI でマージします（手動実行できるのは `main` にある workflow だけです）。
2. 実行します。

   ```
   gh workflow run release.yml -R shin1ohno/kore --ref main -f version=0.1.0
   ```

3. Actions の画面で environment `release` を承認します。
4. Releases の `Kore-0.1.0.dmg` を入れて起動し、アクセシビリティと画面収録を一度だけ許可します。

## （参考）TestFlight 用の準備

Kore の macOS 版では使いません。iOS 版を作る場合に必要になるのは次の 4 つです。
手順は `shin1ohno/yebisu` の `docs/testflight.md` と同じです。

- App Store Connect の app record（bundle ID の登録）
- Apple Distribution 証明書（`.p12`）
- App Store 配布用 provisioning profile
- App Store Connect の API キー
