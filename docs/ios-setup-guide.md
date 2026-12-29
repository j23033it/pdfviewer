# PDF本棚 iOS 導入・7 日更新セットアップ手順（Windows + AltStore Classic）

Mac や有料の Apple Developer Program（年 99 ドル）を使わずに、Windows PC の **AltServer** と iPhone / iPad の **AltStore Classic** を使って「PDF本棚」を導入・更新するための手順です。

> **WireGuard やペアリングファイルは不要です。** 自宅の Windows PC で AltServer を常駐させておけば、同じ Wi-Fi に繋がっているときに自動で 7 日間の署名が更新されます。

---

## 0. 配布 URL（固定）

- **AltStore カスタムソース URL**（常に最新ビルドが配信されます）：
  ```text
  https://github.com/j23033it/pdfviewer/releases/download/ios-latest/source.json
  ```
- **直接インストール用 IPA URL**（緊急時・手動テスト用）：
  ```text
  https://github.com/j23033it/pdfviewer/releases/download/ios-latest/PdfShelf.ipa
  ```

---

## 1. Windows PC 側の準備（初回のみ）

必要なツールは 2 つです。**Microsoft Store 版ではなく、Apple 公式のデスクトップ版** を入れてください。

1. **デスクトップ版 iTunes（Windows 64-bit）**
   - Apple 公式からダウンロードしてインストールする（Microsoft Store 版が入っている場合は先にアンインストール）。
   - ※最近の AltServer では通常 iCloud 不要ですが、インストール時に求められた場合のみデスクトップ版 iCloud（非 Microsoft Store 版）を導入します。
2. **AltServer for Windows**
   - AltStore 公式サイト（`https://altstore.io/`）から Windows 版 **AltServer** をダウンロード・インストールして起動する（タスクバーの通知領域にひし形アイコンが常駐します）。
   - Windows 起動時に自動起動するよう設定しておくと、7 日更新が手間いらずになります。

---

## 2. iPhone / iPad への AltStore インストール（初回のみ USB 接続）

1. **iTunes で Wi-Fi 同期を有効化する**
   - iPhone / iPad を USB ケーブルで Windows PC に接続し、ロック解除して「このコンピュータを信頼」→ パスコード入力。
   - **iTunes** を開き、接続した端末の「概要」画面で **「Wi-Fi 経由でこの iPhone（iPad）と同期」** にチェックを入れて「適用」をクリックする。
2. **AltServer から AltStore をインストールする**
   - タスクバーの **AltServer** アイコンをクリック → **Install AltStore** → 接続中の iPhone / iPad を選択する。
   - 無料の Apple Account（Apple ID）とパスワードを入力してインストールを実行する（2 ファクタ認証コードが出たら入力）。
3. **デベロッパモードとデベロッパアプリを許可する**
   - 端末の「設定 > プライバシーとセキュリティ > **デベロッパモード**」を ON にして端末を再起動する（AltStore を入れた後に出現します）。
   - 「設定 > 一般 > VPN とデバイス管理」で自分の Apple Account を選び、**「信頼」** をタップする。
4. **AltStore にサインインする**
   - 端末で **AltStore** を開き、**Settings > Sign in with Apple ID** から同じ Apple Account でサインインする。

---

## 3. PDF本棚 アプリのインストール（以降は 1 タップ更新）

1. iPhone / iPad と Windows PC（AltServer 起動中）が **同じ Wi-Fi** に接続されている状態で **AltStore** を開く。
2. 下部タブの **Sources** → 右上の **`+`** をタップし、以下のカスタムソース URL を追加する。
   ```text
   https://github.com/j23033it/pdfviewer/releases/download/ios-latest/source.json
   ```
3. 追加された **PDF本棚** ソースを開き、**PDF本棚**（**FREE**）をタップしてインストールする。
4. **PDF本棚** を起動し、右下の **`+`** ボタンからファイル選択（Google Drive を使う場合は端末に Google Drive アプリを入れ、「ファイル」アプリの「場所」で Google Drive を有効化しておく）を開いて PDF を取り込めることを確認する。

### 新しいビルドへのアップデート方法
- `main` に push すると数分で `ios-latest` に最新版が配信されます。
- Windows PC で AltServer が起動している状態で AltStore を開き、**My Apps → 更新（Update）** を 1 タップするだけで最新版に入れ替わります（アプリ内の PDF やしおりは消えません）。

---

## 4. 7 日ごとの再署名を維持するコツ

無料 Apple ID の署名は 7 日間で期限切れになります。

- **基本は自動**：Windows PC で **AltServer** と **iTunes** が起動しており、iPhone / iPad が同じ Wi-Fi にあるとき、AltStore がバックグラウンドで自動的に残り日数を `7 days` に延長します。
- **手動で更新したいとき**：AltStore の **My Apps → Refresh All** を 1 タップします（Wi-Fi で見つからないときは USB で一時接続すれば確実に更新できます）。
- **無料 Apple ID の枠**：同時アクティブは AltStore を含め最大 **3 アプリ**（実質 2 本まで）です。

---

## 5. トラブルシューティング

### サインイン時に `Your account information was entered incorrectly. (-20970)` が出る場合
- パスワード誤りではなく、Apple 側の認証仕様変更に対して AltServer が未対応の場合に発生する既知のエラーです（2026 年 12 月末時点でも AltServer 1.8.7 で発生中：`altstoreio/AltStore#1924`）。
- **何度もログインを連打しないでください**（Apple ID が一時ロックされる恐れがあります）。
- AltStore 公式（`https://github.com/altstoreio/AltStore/releases` または AltServer の Check for Updates）で修正版が出ていないか確認してください。
- 修正版が出るまでの緊急回避としては、上記「0. 配布 URL」の `PdfShelf.ipa` を PC に落とし、`iloader` や `Sideloadly` で USB 経由インストールすれば実機確認できます。

### Wi-Fi 経由で AltServer が見つからない場合
- Windows PC で **iTunes** と **AltServer** の両方が起動しているか確認する。
- Windows ファイアウォールで AltServer のプライベートネットワーク通信が許可されているか確認する。
- 端末と PC が同じ Wi-Fi（ゲスト SSID ではなく通常のローカル LAN）に繋がっているか確認し、改善しない場合は USB 接続でリフレッシュする。
