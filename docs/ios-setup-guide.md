# PDF本棚 iOS 導入・TestFlight 自動配信・Google Drive 同期セットアップ手順（Windows 環境）

## 1. 全体の流れと審査待ち期間中の進め方

Windows PC、Git for Windows、GitHub のリポジトリ管理権限、iOS / iPadOS 17 以上の端末を用意します。Mac での署名とアップロードは GitHub Actions が担当します。

- **Apple Developer Program の加入審査中**は先に第 7 章の Google Cloud 設定を済ませます。GitHub の Actions → PDF本棚 iOS で実行を開き、`build` の単体テストと Release ビルド、Artifacts の `PdfShelf-Screenshots-iPhone` と `PdfShelf-Screenshots-iPad` を確認します。PR と各ブランチへの push、手動実行で検証できます。
- **加入後**は第 2〜5 章で署名と配信の準備をしてから、第 6 章で実機に導入します。配信は `main` への push または手動実行が対象です。必須 Secrets が不足している間は配信だけをスキップします。

## 2. Windows で配布証明書（.p12）を作る

1. Git Bash を開き、以下のメールアドレスと氏名を自分のものに変更して実行します。リポジトリやクラウド同期フォルダーの外で作業します。秘密鍵用のパスフレーズを設定し、CSR 作成時にも入力します。

```bash
mkdir -p "$HOME/pdfshelf-signing"
cd "$HOME/pdfshelf-signing"
umask 077
openssl genrsa -aes256 -out dist.key 2048
MSYS_NO_PATHCONV=1 openssl req -new -key dist.key -out dist.csr -subj "/emailAddress=me@example.com/CN=Taro Yamada/C=JP"
```

2. [Apple Developer の Certificates](https://developer.apple.com/account/resources/certificates/list) で「＋」→ Apple Distribution → Continue と進み、`dist.csr` だけをアップロードします。発行した証明書をダウンロードし、同じ作業フォルダーに `distribution.cer` として保存します。
3. Git Bash で次を実行します。秘密鍵のパスフレーズに続いて、Export Password に空でないパスワードを設定します。後者が `IOS_DIST_CERT_PASSWORD` です。

```bash
openssl x509 -inform DER -in distribution.cer -out distribution.pem
openssl pkcs12 -export -inkey dist.key -in distribution.pem -out dist.p12 -name "Apple Distribution"
```

4. PowerShell で次を実行し、クリップボードの内容を第 5 章の `IOS_DIST_CERT_P12_BASE64` に貼り付けます。Base64 は暗号化ではありません。クリップボード履歴・同期を無効にし、登録後に `Set-Clipboard -Value ''` で消去してください。鍵とパスワードは安全に保管します。

```powershell
Set-Location "$HOME\pdfshelf-signing"
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\dist.p12")) | Set-Clipboard
```

## 3. App ID、アプリ、配布用プロファイルを登録する

1. [Apple Developer](https://developer.apple.com/account/) の Membership details で Team ID を控えます。Certificates, Identifiers & Profiles → Identifiers →「＋」→ App IDs → App を選び、Explicit に `xyz.0030514.pdfviewer` を入力して登録します。
2. [App Store Connect](https://appstoreconnect.apple.com/) の「アプリ」→「＋」→「新規アプリ」で iOS、日本語、登録した Bundle ID を選びます。名前は「PDF本棚」など使用可能な名前、SKU はチーム内で一意の値（例 `pdfshelf-ios-001`）にします。
3. Apple Developer の Profiles →「＋」→ Distribution → App Store Connect を選びます。[配布用プロファイルの作成手順](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/)に沿って上記 App ID と第 2 章の証明書を選び、名前を `PdfShelf Distribution` などにして生成します。ダウンロードしたファイルを作業フォルダーに `dist.mobileprovision` として保存します。
4. 第 2 章の PowerShell で以下を実行し、`IOS_PROVISION_PROFILE_BASE64` に登録します。

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\dist.mobileprovision")) | Set-Clipboard
```

## 4. App Store Connect API キー（.p8）を発行する

App Store Connect の「ユーザとアクセス」→「統合」→ App Store Connect API を開きます。初回にアクセス申請が表示されたら Account Holder が申請します。[チームキー](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/)で「＋」を押し、名前を `PdfShelf CI`、アクセスを Developer にして生成します。Key ID と Issuer ID を控え、**一度しかダウンロードできない秘密鍵**を上記フォルダーに保存します。下のファイル名を実際のものに置き換え、結果を `ASC_PRIVATE_KEY_P8_BASE64` に登録します。

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\AuthKey_ABCDEFGHIJ.p8")) | Set-Clipboard
```

## 5. GitHub Secrets 登録一覧

リポジトリの Settings → Secrets and variables → Actions → New repository secret で 1 件ずつ登録します。ファイルそのものや値をコミットしたり Releases に添付したりしないでください。

| 名前 | 必須 | 値 |
|---|---|---|
| `APPLE_TEAM_ID` | はい | Apple Developer の Team ID |
| `IOS_DIST_CERT_P12_BASE64` | はい | dist.p12 の Base64 |
| `IOS_DIST_CERT_PASSWORD` | はい | .p12 の Export Password をそのまま入力 |
| `IOS_PROVISION_PROFILE_BASE64` | はい | dist.mobileprovision の Base64 |
| `ASC_KEY_ID` | はい | チームキーの Key ID |
| `ASC_ISSUER_ID` | はい | チームキーの Issuer ID |
| `ASC_PRIVATE_KEY_P8_BASE64` | はい | AuthKey_….p8 の Base64 |
| `GOOGLE_OAUTH_CLIENT_ID` | 任意 | 第 7 章の iOS 用クライアント ID |

## 6. TestFlight への配信と iPhone / iPad へのインストール

1. `main` に push するか、Actions → PDF本棚 iOS → Run workflow で信頼できるブランチを選んで実行します。手動実行では選択したブランチが配信対象です。`build` 成功後、`testflight` が署名とアップロードを行います。画面撮影は独立して進みます。
2. 実行サマリーにスキップ表示がないことを確認します。Apple の処理が終わったら App Store Connect → 対象アプリ → TestFlight → 内部テストでグループを作り、自動配信を有効にします。自分の App Store Connect アカウントをテスターに追加し、初回ビルドが一覧になければ手動で追加します。
3. 各端末の App Store から [TestFlight](https://apps.apple.com/jp/app/testflight/id899247664) を入れ、招待メールから参加して「インストール」を押します。次回から「アップデート」または自動更新を使います。週ごとの再署名は不要です。[各ビルドは最長 90 日間有効](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers)です。期限前に新しい実行で配信し、端末を更新してください。旧ビルドの期限は変わりません。

## 7. Google Drive 同期のセットアップ

### Google Cloud での準備

1. [Google Cloud Console](https://console.cloud.google.com/) でプロジェクトを作成または選択し、「API とサービス」→「ライブラリ」から Google Drive API を有効にします。全端末で同じプロジェクトを使います。
2. Google Auth Platform の「ブランディング」でアプリ名、サポートメール、連絡先を登録します。「対象」で個人アカウントなら「外部」を選び、テスト中は自分をテストユーザーに追加します。「データアクセス」では `openid`、`email`、`profile`、`https://www.googleapis.com/auth/drive.file` を使います。
3. 継続利用する場合は、まず「ブランディング」でホームページ、プライバシーポリシーの URL、承認済みドメインを保存します。その後、「対象」から「アプリを公開」を選び、**本番（In production）**にします。外部のテスト公開では Drive 権限を含むため、[リフレッシュトークンが 7 日で失効](https://developers.google.com/identity/protocols/oauth2#expiration)し、再ログインが必要になります。本番移行後に再認証すると、この期限の適用を避けられます。権限の取り消しなどで再認証が必要になる場合はあります。
4. 「クライアント」→「クライアントを作成」→「iOS」で Bundle ID に `xyz.0030514.pdfviewer` を入力します。発行された `.apps.googleusercontent.com` で終わる ID を第 5 章の Secret `GOOGLE_OAUTH_CLIENT_ID` に登録して再ビルドします。有効な ID が組み込まれている場合、新規ログイン・再ログイン時には端末の保存値よりもその ID が優先され、未ログイン時の設定 → Google Drive 同期には説明文と「Google アカウントでログイン」ボタンだけが表示されます。未設定または無効な場合のみ「iOS用OAuthクライアントID」欄が表示されるので、各端末で ID を確認・入力します。既存セッションのトークン更新には発行時の ID を使います。クライアントシークレットやトークンは入力しません。

### 端末を順番に接続する

1. 本が入っている端末で「Google アカウントでログイン」を押し、同期先を選んで許可します。未確認アプリの警告が出た場合は自分のプロジェクトと権限を確認し、「詳細」→「移動」が表示されれば進めます。通常は初回の同意で済みます。管理者による制限がある場合は管理者に確認します。
2. Drive の「PDF本棚」に台帳・表紙・PDF が転送されます。初回の同時作成を避けるため、転送完了と「最終同期」を確認してから 2 台目で同じアカウントにログインします。別端末で本を開くか、長押しして「端末にダウンロード」を選ぶと本体を取得できます。
3. 容量を空けるときは同期済みの本を長押しして「端末のキャッシュを削除」を選びます。設定から一括削除もできます。**「本を削除」は次回同期で Drive と他端末の本・しおりも削除します。** 取り込み元の原本には影響しません。
4. 「ログアウト」はこの端末のセッションだけを削除し、本棚と他端末の同期は残ります。「全端末の Google 連携を解除」は確認後に認可を取り消し、同じアカウントの他端末でも同期が停止します。別アカウントへの誤送信を防ぐため、再接続には以前同期した Google アカウントが必要です。

開くだけで更新される最終閲覧日時（`lastRead`）とページ位置（`pageIndex`）は別々に同期します。しおりは ID ごとに統合し、同じページは新しい編集、編集と削除が同時なら削除を優先します。

キャッシュ削除の直前に、Drive に同じサイズの PDF があり、ゴミ箱に入っていないことを確認します。通信できないときは端末に残ります。Drive 上の PDF がない場合やサイズが異なる場合は、PDF が残っている端末で「今すぐ同期」を押してください。

配布時は `PDFSHELF_*` ビルド変数でアプリだけに署名設定を渡します。追加の Secrets 登録は不要です。アプリには `PrivacyInfo.xcprivacy` が含まれ、UserDefaults の用途は CA92.1 です。

## 8. トラブルシューティング

| 症状 | 確認と対処 |
|---|---|
| Actions は成功したが配信されない | 実行サマリーの不足名を第 5 章と照合し、登録後に新しい手動実行を開始します。PR と main 以外への push は配信対象外です。 |
| 署名やプロファイルが一致しない | Team ID、Bundle ID、証明書の期限、プロファイルに含まれる証明書と .p12 の一致を確認します。証明書を更新したらプロファイルも再発行し、両方の Secrets を更新します。 |
| ビルド番号が重複する | 同じ実行の再試行では番号が変わりません。Run workflow で新しい実行を開始します。 |
| Google アカウントの再ログインが必要です | 認証が失効した場合（`invalid_grant`）は設定で同じアカウントに再ログインします。 |
| Drive へのアクセスが許可されない | ログイン時に `drive.file` を許可してください。権限がない場合、セッションは保存されません。 |
| 組み込みの OAuth クライアント ID を変更した | 既存セッションは発行時の ID でトークン更新を続けます。ID の無効化や不一致で再ログインが必要になったら、設定の「再ログイン」を選ぶか、ログアウトして再度ログインすると、新しい組み込み ID に切り替わります。 |
| 7 日ごとに Google の再ログインが必要 | OAuth を本番公開し、同じアカウントでログインし直します。ビルドに組み込んだ ID または端末で入力した ID も確認します。 |
| 大容量 PDF の転送が中断した | 通信と空き容量を確認し、送信元でアプリを開いて「今すぐ同期」を押すか本棚を下に引きます。8 MiB 単位の送信は保存済みセッションの続きから再開します。期限切れなら再送します。受信は本を開き直すと一時ファイルの続きから Range で再開し、範囲が無効なら先頭から取得します。 |
