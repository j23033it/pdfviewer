# PDF本棚（pdfviewer）設計書

> 作成日：2026-12-29
> 対象：iPhone / iPad（iOS 17.0 以上）向け 自分専用 PDF 本棚アプリ「PDF本棚」

---

## 1. 目的と前提

- **UI 言語**：日本語
- **技術スタック**：SwiftUI + PDFKit（Apple 標準フレームワーク中心、外部ライブラリ依存ゼロ）
- **アプリ識別情報**：
  - 表示名：`PDF本棚`
  - リポジトリ：`j23033it/pdfviewer`
  - Bundle ID：`xyz.0030514.pdfviewer`
- **開発・配布環境**：Windows で開発し、Apple Developer Program に加入して GitHub Actions（`xcode-27`）で署名し、TestFlight で配布する。
- **複数端末**：ローカルだけでも利用できる。同じ Google アカウントで iPhone と iPad の本棚を同期できる。

---

## 2. 機能要件（最小構成＋確定仕様）

### 2.1 本棚・ファイル取り込み
- 表紙のグリッド表示（iPhone / iPad の画面幅に応じて列数を適応調整）。
- 各カードに表紙サムネイル、タイトル、現在ページ / 総ページ、進捗バー、開き方向バッジ、ファイルサイズを表示。
- 右下のフローティング `+` ボタンから iOS 標準ファイル選択（`UIDocumentPickerViewController`）を開き、端末内・iCloud Drive・Google Drive（「ファイル」アプリ連携）などの PDF を選択可能にする。
- 選択した PDF はクラウド参照のままにせず、アプリ内のローカル領域（`Application Support/PdfShelf/Books/<UUID>.pdf`）へコピー保存する。
- 長押しコンテキストメニューから「開き方向を切替（左開き / 右開き）」「タイトルを変更」「本を削除（次回同期で他端末にも反映）」を実行可能にする。
- タイトルによる本棚内フィルタリングおよび並び替え（最近読んだ順 / 追加順 / タイトル順）。

- 元のファイル名とサイズを記録し、同名・同サイズの再追加は確認する。最近読んだ順では未読本の追加日時を使う。
- ダウンロード待ちは不定進捗で中止可能とし、コピー開始後は1%または0.1秒ごとに進捗を更新する。
- 既存の台帳を正常に読み込んだ場合だけ、再開用の部分ダウンロードを除く一時ファイルと台帳外のPDF・表紙を起動時に削除する。読み込み失敗時は元の台帳を保持し、再読み込みに成功するまで保存しない。

### 2.2 閲覧（横めくり・開き方向・iPad 見開き・前回再開）
- 横方向ページめくり（スワイプによるネイティブページ遷移）。
- 本ごとに **左開き（LTR） / 右開き（RTL）** を切り替え・永続化。
- iPhone / iPad ともに単ページ横めくりを基本とし、**iPad 横向き（または画面幅が十分な環境）では 2 ページ見開き（単ページ / 見開きの切替可）** に対応。
- 本ごとに前回開いていたページ位置を自動保存し、次回オープン時に同じページから再開。
- PDFKit 標準の **文字の選択とコピー** をそのまま利用可能にする（ジェスチャー競合を起こさない）。
- 画面タップで上下ツールバーの表示 / 非表示を切り替え、没入閲覧できる。

- PDFはバックグラウンドで開き、0ページの文書はエラーを表示する。復帰先が表示されるまでページ通知を保存しない。見開きでは表示中の両ページのしおりを確認する。
- 目次は読み込み中と項目なしを区別する。ダブルタップ、リンク、選択解除ではツールバーを切り替えない。

### 2.3 高速ページ遷移（下部シークバー）
- 閲覧画面の下部にページ移動用シークバーを表示。
- ドラッグ操作で任意ページへ高速移動できる。
- 右開きの本では右端が先頭ページ・左端が最終ページとなる直感的な方向で動作し、進捗も右端から左へ塗り、両端にページ番号を表示。
- ドラッグ中は中央付近に現在ページ / 総ページ数（該当する目次タイトルがあれば併記）のフローティングインジケータを表示し、ページ遷移は適度にスロットリングして 500MB 超の PDF でも引っかかりを防ぐ。

### 2.4 目次（PDF アウトライン）
- PDF に埋め込まれているアウトライン（`PDFOutline`）を階層ごとに字下げし、初期状態では全章を展開する。章ごと、または一括で折りたたみ・展開できる。
- 現在ページ以前で最も近い項目を左端の縦線と太字で示し、目次を開いたときにその項目までスクロールする。同じ開始ページではシークバーと共通で目次順の後の項目（親章より子節）を優先する。折りたたみで隠れた場合は表示中の最も近い祖先を強調する。
- ページ番号のある項目はタップで該当ページへ移動する。移動先のない見出しはタイトルのタップで子項目を開閉でき、子項目もなければ非活性にする。
- アウトラインがない PDF では分かりやすい空状態メッセージを表示。

### 2.5 本文検索（前後文脈付き・非同期）
- OCR 済み PDF の本文テキストを検索し、結果を **前後の文脈（スニペット）＋ページ番号付き** で一覧表示。
- ヒット語句をスニペット内で強調表示し、タップで該当ページへジャンプ＋ページ内のヒット箇所をハイライト。
- 検索中でも画面を止めず、進捗（検索済みページ / 総ページ数）と逐次ヒットを表示し、検索語変更や中断ボタンで即キャンセル可能。

- 改行をまたぐ語句は元のUTF-16範囲で強調する。検索結果は閲覧中保持し、25ページまたは0.15秒ごとに配信する。50ページごとに文書を開き直す。再読み込みに失敗した場合は検索済みの結果をすべて表示し、途中終了の理由を知らせる。1,000件で検索を終了して上限を表示する。

### 2.6 しおり（ブックマーク）
- 前回位置の自動再開に加え、各ページに最大1件のしおり（ブックマーク）を登録・解除・一覧表示・メモ編集・タップジャンプ可能。
- 一覧上部のボタンで現在ページにしおりを追加でき、登録済みならメモ編集を開く。
- しおりデータは PDF には一切書き込まず、アプリ側の永続ストアに保存する。

### 2.7 マルチデバイス同期（Google Drive）

ログインは任意。認証には ASWebAuthenticationSession と PKCE（S256）を使い、トークンとクライアント ID は Keychain に保存する。端末の本棚を別アカウントに誤送信しないよう、初回同期先のメールアドレスを端末の設定に保持し、ログアウト後の再接続先を照合する。デモモードでは認証サービスを生成しない。

ビルド時の `GOOGLE_OAUTH_CLIENT_ID`（Info.plist の `GoogleOAuthClientID`）は前後の空白と改行を除いて検証する。有効な場合は新規ログイン・再ログイン時に Keychain の保存値より優先し、未ログイン時の設定画面には説明文と「Google アカウントでログイン」ボタンだけを表示する。未設定または無効な場合は ID 入力欄を表示し、保存値があれば初期値に使う。既存セッションのトークン更新には発行時の ID を使い、Keychain にその ID がない場合のみログイン用の ID を使う。

- Drive の「PDF本棚」に library-sync.json、books、thumbnails を作成する。フォルダとファイルの識別には appProperties の pdfShelfRole を使う。対象はアプリから作成したファイルで、権限は drive.file に限定する。
- 台帳はバージョン 2。書誌と全体設定はそれぞれ更新日時で選ぶ。開いたときは最終閲覧日時（`lastRead`）だけを更新し、両端末の新しい方を採用する。ページ位置（`pageIndex`）が変わったときだけ `readingStateUpdatedAt` を更新する。閲覧中も同期結果を反映し、スライダー操作中はページ移動を保留する。
- しおりは ID ごとに新しい編集を選び、削除日時が編集日時と同じか新しければ削除を優先する。同一ページでは新しいしおりを残す。本の削除履歴は最終閲覧日時だけでは取り消さない。復活時は削除以前の PDF と表紙の ID を無効化する。各 ID の変更日時は個別に保持する。端末間の時計のずれは競合判定に影響する。
- 閲覧とページ変更は 3 秒後、その他の変更は 1 秒後に同期を予約する。閲覧終了、復帰、背面移行時は直ちに同期を要求する。背面では `PdfShelfSync` の実行時間を申請し、同期終了時または OS の期限通知で解放する。完了は保証されない。
- 台帳は取得時と保存直前の `modifiedTime` と内容を比較し、ETag があれば `If-Match` も送る。競合時は再取得して一度再試行する。条件が無視された場合の確認直後の書き込みや初回同時作成は完全には排他できない。
- ログイン時に `drive.file` が許可されなければセッションを保存しない。`invalid_grant` では本棚と設定で再ログインを案内する。Keychain は初回ロック解除後にこの端末だけで利用可能とする。通常のログアウトはこの端末のセッションだけを削除する。「全端末の Google 連携を解除」は確認後に `/revoke` を呼び、他端末の同期も停止する。
- 8 MiB 単位の送信では `SyncState/upload-<UUID>.json` にセッション URI を保存し、再開前に空の PUT で送信済み範囲を確認する。失効時は新規セッションを作る。受信は 256 KiB 単位で一時ファイルに書き、Range 要求に対して 206 なら追記、200 なら上書き、416 なら破棄して再取得する。429、5xx、一時的な通信障害は 1、2、4 秒待って最大 3 回再試行する。
- 個別・一括キャッシュ削除の直前に Drive 上の存在、ゴミ箱外、サイズ一致を確認する。確認不能なら端末の PDF を保持する。404、ゴミ箱内、サイズ不一致の場合はダウンロード時も ID を無効にし、実体のある端末から再送する。本の削除時は転送を止め、保存済み ID と検索で見つけたファイル、一時ファイル、送信セッションを削除する。
- 同期済みの本は「端末のキャッシュを削除」でこの端末の PDF だけを解放できる。「本を削除」はしおりを含めて同期先からも削除する。

---

## 3. 大容量 OCR PDF（500MB 以上）に対する非機能設計

| 領域 | 方針・実装ルール |
|---|---|
| **PDF 非破壊原則** | `PDFDocument.write` 等による PDF ファイルへの書き戻しは一切行わない。例外は `#if DEBUG` 内での UI テスト用デモ PDF フィクスチャの新規生成のみ。Release ビルドには PDF 編集・生成コードを含めず、どのビルドにもユーザーが取り込んだ PDF への書き戻しコードを含めない。すべてのメタデータ・しおり・設定は `Application Support/PdfShelf/library.json` に保存する。 |
| **メモリ安全（閲覧）** | `Data(contentsOf:)` および `PDFDocument(data:)` は使用禁止。必ず `PDFDocument(url:)` を使い、PDFKit のオンデマンド読み込みに任せる。 |
| **非ブロッキング取り込み** | `UIDocumentPickerViewController(..., asCopy: false)` でセキュリティスコープ URL を取得し、最大2件の専用 OperationQueue で `NSFileCoordinator` ＋チャンク（1MB 単位）ストリーミングコピーを実行。進捗を本棚上部のバナーに表示し、取り込み中も本棚操作・他の本の閲覧を止めない。一時ファイルへ書き出し完了後に原子的に配置し、iCloud バックアップ対象外（`isExcludedFromBackup = true`）に設定する。 |
| **表紙サムネイルキャッシュ** | 取り込み完了時にバックグラウンドで 1 ページ目のみ適度な解像度（長辺 480px 程度）の JPEG に書き出して `Thumbnails/<UUID>.jpg` にキャッシュ。本棚画面ではサムネイル画像のみ読み込み、PDF 本体は開かない。 |
| **非ブロッキング検索** | 閲覧用 `PDFView` とは独立した `PDFDocument(url:)` をバックグラウンドタスクで開き、ページ単位で `autoreleasepool` を使って `page.string` を走査する。毎ページ `Task.isCancelled` を確認し、見つかったヒットと進捗をバッチ配信することで UI を止めず低メモリを維持する。 |
| **Drive 転送とキャッシュ** | 台帳と表紙は自動同期する。PDF は 8 MiB チャンクの Resumable Upload で送信し、他端末では閲覧時または長押し操作で取得する。URLSession でディスクにストリーミングダウンロードし、一時ファイルをバックアップ対象外に設定してから移動する。キャッシュ削除には Drive 上の実体とサイズの確認が必要。 |

---

## 4. 触覚フィードバック（Haptics）設計

Apple HIG に準拠し、設定画面から ON / OFF できる。

ジェネレータはメインアクターで保持・再利用する。シークバーのドラッグ開始時と `.selection` の発火後に `prepare()` を呼び、次のイベントに備える。

iOS / iPadOS 17.5 以降では `init(view:)` などでアクティブなウィンドウに紐付ける。紐付け先が解放されていなければ、一時的に非アクティブになっても再利用する。別のウィンドウに切り替わったときは、元のウィンドウから4個のジェネレータを `removeInteraction(_:)` で取り外してから作り直す。旧 OS や初期化時にウィンドウを取得できない場合はビューなしで初期化する。

実機では CoreHaptics の `supportsHaptics` で本体の対応可否を判定する。非対応端末では設定欄に注記を表示し、同期先の iPhone や対応アクセサリ向けにトグルを維持する。シミュレーターでは UI テスト用に iPad を非対応として扱う。

| 操作 | 種別 | 目的 |
|---|---|---|
| ページめくり確定・シークバーのページ変化（間引きあり）・開き方向切替・表示モード切替 | `.selection` | 軽快な切替の手応え |
| ＋ボタン押下・ツールバーでのしおり解除・目次/検索/しおりからのジャンプ | `.impact(weight: .light)` | 確かな操作感 |
| 本の削除確認を開く操作 | `.impact(weight: .medium)` | アクションの区切り |
| PDF 取り込み完了・しおり追加 | `.success` | 完了の安心感 |
| 検索結果 0 件 | `.warning` | 注意喚起 |
| 取り込み失敗・PDF 破損などのエラー | `.error` | 失敗の即時伝達 |

---

## 5. モジュール構成

```text
ios/
├── generate-icon.py
├── screenshots.py                   # シミュレーターの起動・撮影・PNG 回収
├── UITests/
│   └── PdfShelfUITests.swift        # 画面操作と撮影
├── project.yml                      # XcodeGen プロジェクト定義
├── Packages/
│   └── PdfShelfCore/                # 純粋 Swift（SwiftPM + XCTest）
│       ├── Package.swift
│       ├── Sources/PdfShelfCore/
│       │   ├── GoogleOAuthHelper.swift
│       │   ├── SyncMerger.swift
│       │   ├── Models.swift
│       │   ├── LibraryStore.swift
│       │   ├── PageNavigationMath.swift
│       │   └── SearchSnippetFormatter.swift
│       └── Tests/PdfShelfCoreTests/
│           ├── GoogleOAuthHelperTests.swift
│           ├── SyncMergerTests.swift
│           ├── LibraryStoreTests.swift
│           ├── PageNavigationMathTests.swift
│           └── SearchSnippetFormatterTests.swift
└── App/                             # SwiftUI + PDFKit アプリ本体
    ├── PdfShelfApp.swift
    ├── Services/
    │   ├── UITestDemo.swift         # Debug 専用のデモ PDF 生成
    │   ├── AppState.swift
    │   ├── KeychainStore.swift
    │   ├── GoogleAuthService.swift
    │   ├── GoogleDriveClient.swift
    │   ├── SyncCoordinator.swift
    │   ├── HapticManager.swift
    │   ├── PDFStorageManager.swift
    │   ├── PDFSearchEngine.swift
    │   └── PDFOutlineExtractor.swift
    ├── Views/
    │   ├── BookshelfView.swift
    │   ├── BookCoverCard.swift
    │   ├── ReaderView.swift
    │   ├── PDFKitReaderView.swift
    │   ├── OutlineSheetView.swift
    │   ├── SearchSheetView.swift
    │   ├── BookmarksSheetView.swift
    │   ├── DocumentPickerView.swift
    │   └── SettingsSheetView.swift
    └── Resources/
        ├── Info.plist               # XcodeGen が生成
        ├── PrivacyInfo.xcprivacy
        └── Assets.xcassets/
            ├── Contents.json
            ├── AccentColor.colorset/Contents.json
            └── AppIcon.appiconset/
                ├── Contents.json
                └── AppIcon.png
```

---

## 6. ビルド・配布パイプライン

`.github/workflows/ios-build.yml` の各ジョブの制限時間は 35 分とする。`build` と `testflight` は `xcode-27` で実行し、ビルドと TestFlight 配信の前にそれぞれ iOS 27 SDK 以降を使用していることを確認する。`screenshots` は、シミュレータの起動不具合（actions/runner-images#15553）を修正した `xcode-27` イメージが公開されるまで、`macos-latest` で実行する。

- `build` は PR、push、手動実行で PdfShelfCore の単体テスト、XcodeGen によるプロジェクト生成、Release（iphoneos、`CODE_SIGNING_ALLOWED=NO`）のコンパイル検証を行う。
- `screenshots` は build と並行して iPhone と iPad で UI テストを実行する。片方が失敗してももう片方は続行する。デモ本棚・閲覧・目次・本文検索・しおり・設定とダークモードの本棚・閲覧を撮影し、PNG を `PdfShelf-Screenshots-iPhone` と `PdfShelf-Screenshots-iPad` に保存する。
- アプリだけが `PDFSHELF_DEVELOPMENT_TEAM`、`PDFSHELF_CODE_SIGN_STYLE`、`PDFSHELF_CODE_SIGN_IDENTITY`、`PDFSHELF_PROVISIONING_PROFILE_SPECIFIER` を署名設定に反映する。`PrivacyInfo.xcprivacy` をリソースに含め、追跡なし、収集項目なし、UserDefaults の用途 CA92.1 を宣言する。
- `testflight` は `main` への push と手動実行で `build` 成功後に直列で実行する。必須 Secrets 7 件のうち未設定の名前を実行サマリーに表示し、不足時は配信をスキップして正常終了する。設定済みなら一時キーチェーンに Apple Distribution 証明書を取り込み、手動署名でアーカイブし、App Store Connect 用に書き出した IPA を API キーでアップロードする。終了時に署名用の一時ファイルを削除する。

バージョンは `1.0.<実行番号>`、ビルド番号は実行番号。`ios/project.yml` から生成する Info.plist に `ITSAppUsesNonExemptEncryption: false` と任意の `GoogleOAuthClientID` を設定する。アイコン再生成には Pillow と `python ios/generate-icon.py` を使う。

[Windows での TestFlight 導入・自動配信・同期手順](ios-setup-guide.md)
