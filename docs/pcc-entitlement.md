# Private Cloud Compute を使えるようにする

Kore の「Apple Private Cloud Compute」は、Apple が開発者アカウントに付与する entitlement `com.apple.developer.private-cloud-compute` がないと失敗します（work pro では `ModelManagerError 1046`）。entitlement が下りたら、手元の Mac だけで使う署名でビルドします。

## 始める前に

- 条件（[Apple のページ](https://developer.apple.com/private-cloud-compute/)）: App Store Small Business Program に登録していること、App Store の初回ダウンロードが全アプリ合計で 200 万未満であること。
- このページが挙げる配布方法は App Store と、テスト用の TestFlight・ad hoc だけです。開発用の署名で手元の Mac から使えるかは書かれていません。手順 6 でプロファイルに entitlement が入らなければ、そこで行き止まりになります。
- Developer ID で配る版（GitHub Release）には、この entitlement を入れません。

## 手順（1〜5 は Account Holder の操作）

1. **Small Business Program に登録する。** App Store Connect で Paid Apps 契約（Schedule 2）に同意してから、[登録ページ](https://developer.apple.com/app-store/small-business-program/enroll/)で申し込みます。条件は前年と今年の収益がそれぞれ 100 万ドル以下です。
2. **App ID を作る。** [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list) → Identifiers → 「+」 → App IDs → App。Platform は macOS、Bundle ID は Explicit で `be.ohno.kore` にします。
3. **entitlement を申請する。** 作った App ID を開き、Capability Requests タブで Private Cloud Compute の Request を押します。タブに出ない場合は[申請フォーム](https://developer.apple.com/contact/request/private-cloud-compute/)を使います。
4. **承認後に有効にする。** 同じ App ID の Capabilities タブで Private Cloud Compute を有効にして保存します。
5. **使う Mac を登録する。** 各 Mac で次を実行して、出た値を Devices に macOS の端末として追加します。

   ```sh
   system_profiler SPHardwareDataType | awk -F': ' '/Provisioning UDID/ {print $2}'
   ```

   work pro は会社の Mac です。個人の開発者アカウントに登録してよいか、先に確認してください。
6. **プロファイルを作って置く。** Profiles → 「+」 → macOS App Development → App ID `be.ohno.kore` → Apple Development 証明書 → 登録した Mac、の順に選んでダウンロードします。各 Mac に置きます。

   ```sh
   mkdir -p ~/.config/kore && mv ~/Downloads/*.provisionprofile ~/.config/kore/Kore.provisionprofile
   ```
7. **ビルドする。** その Mac の「ターミナル」で実行します（ssh 越しでは、署名の鍵があるキーチェーンが開かず失敗します）。

   ```sh
   scripts/bundle.sh && open dist/Kore.app
   ```

   `warning: ... does not grant Private Cloud Compute` と出たら、手順 4 のあとでプロファイルを作り直してください。
8. **確かめる。** モデルで「Apple Private Cloud Compute」を選んで聞きます。

署名が変わるので、初回はアクセシビリティと画面収録を許可し直します。同じ証明書で署名し続ける間は、作り直しても許可は残る見込みです。
