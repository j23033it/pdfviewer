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
  - SideStore カスタムソース URL：`https://github.com/j23033it/pdfviewer/releases/download/ios-latest/source.json`
- **開発・配布環境**：Windows のみ（Mac なし）。XcodeGen（`ios/project.yml`）＋ GitHub Actions（`macos-latest`）で署名なし `.ipa` と `source.json` を自動ビルド・配信し、iPhone / iPad の SideStore ＋ WireGuard ＋ iOS オートメーションで 7 日自動更新する。

---

## 2. 機能要件（最小構成＋確定仕様）

### 2.1 本棚・ファイル取り込み
- 表紙のグリッド表示（iPhone / iPad の画面幅に応じて列数を適応調整）。
- 各カードに表紙サムネイル、タイトル、現在ページ / 総ページ、進捗バー、開き方向バッジ、ファイルサイズを表示。
- 右下のフローティング `+` ボタンから iOS 標準ファイル選択（`UIDocumentPickerViewController`）を開き、端末内・iCloud Drive・Google Drive（「ファイル」アプリ連携）などの PDF を選択可能にする。
- 選択した PDF はクラウド参照のままにせず、アプリ内のローカル領域（`Application Support/PdfShelf/Books/<UUID>.pdf`）へコピー保存する。
- 長押しコンテキストメニューから「開き方向を切替（左開き / 右開き）」「タイトルを変更」「本を削除（ローカルコピー＆サムネイル削除）」を実行可能にする。
- タイトルによる本棚内フィルタリングおよび並び替え（最近読んだ順 / 追加順 / タイトル順）。

- 元のファイル名とサイズを記録し、同名・同サイズの再追加は確認する。最近読んだ順では未読本の追加日時を使う。
- ダウンロード待ちは不定進捗で中止可能とし、コピー開始後は1%または0.1秒ごとに進捗を更新する。
- 既存の台帳を正常に読み込んだ場合だけ、一時ファイルと台帳外のPDF・表紙を起動時に削除する。読み込み失敗時は元の台帳を保持し、再読み込みに成功するまで保存しない。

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

---

## 3. 大容量 OCR PDF（500MB 以上）に対する非機能設計

| 領域 | 方針・実装ルール |
|---|---|
| **PDF 非破壊原則** | `PDFDocument.write` 等による PDF ファイルへの書き戻しは一切行わない。例外は `#if DEBUG` 内での UI テスト用デモ PDF フィクスチャの新規生成のみ。Release ビルドには PDF 編集・生成コードを含めず、どのビルドにもユーザーが取り込んだ PDF への書き戻しコードを含めない。すべてのメタデータ・しおり・設定は `Application Support/PdfShelf/library.json` に保存する。 |
| **メモリ安全（閲覧）** | `Data(contentsOf:)` および `PDFDocument(data:)` は使用禁止。必ず `PDFDocument(url:)` を使い、PDFKit のオンデマンド読み込みに任せる。 |
| **非ブロッキング取り込み** | `UIDocumentPickerViewController(..., asCopy: false)` でセキュリティスコープ URL を取得し、最大2件の専用 OperationQueue で `NSFileCoordinator` ＋チャンク（1MB 単位）ストリーミングコピーを実行。進捗を本棚上部のバナーに表示し、取り込み中も本棚操作・他の本の閲覧を止めない。一時ファイルへ書き出し完了後に原子的に配置し、iCloud バックアップ対象外（`isExcludedFromBackup = true`）に設定する。 |
| **表紙サムネイルキャッシュ** | 取り込み完了時にバックグラウンドで 1 ページ目のみ適度な解像度（長辺 480px 程度）の JPEG に書き出して `Thumbnails/<UUID>.jpg` にキャッシュ。本棚画面ではサムネイル画像のみ読み込み、PDF 本体は開かない。 |
| **非ブロッキング検索** | 閲覧用 `PDFView` とは独立した `PDFDocument(url:)` をバックグラウンドタスクで開き、ページ単位で `autoreleasepool` を使って `page.string` を走査する。毎ページ `Task.isCancelled` を確認し、見つかったヒットと進捗をバッチ配信することで UI を止めず低メモリを維持する。 |

---

## 4. 触覚フィードバック（Haptics）設計

Apple HIG に準拠し、設定画面から ON / OFF できる。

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
├── screenshots.py                   # シミュレーターの起動・撮影・PNG 回収
├── UITests/
│   └── PdfShelfUITests.swift        # 画面操作と撮影
├── project.yml                      # XcodeGen プロジェクト定義
├── Packages/
│   └── PdfShelfCore/                # 純粋 Swift（SwiftPM + XCTest）
│       ├── Package.swift
│       ├── Sources/PdfShelfCore/
│       │   ├── Models.swift
│       │   ├── LibraryStore.swift
│       │   ├── PageNavigationMath.swift
│       │   └── SearchSnippetFormatter.swift
│       └── Tests/PdfShelfCoreTests/
│           ├── LibraryStoreTests.swift
│           ├── PageNavigationMathTests.swift
│           └── SearchSnippetFormatterTests.swift
└── App/                             # SwiftUI + PDFKit アプリ本体
    ├── PdfShelfApp.swift
    ├── Services/
    │   ├── UITestDemo.swift         # Debug 専用のデモ PDF 生成
    │   ├── AppState.swift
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
        ├── Info.plist
        └── Assets.xcassets/
```

---

## 6. ビルド・配布パイプライン（GitHub Actions + SideStore）

- ワークフロー：`.github/workflows/ios-build.yml`
- 処理フロー：
  1. `PdfShelfCore` のユニットテスト（`swift test`）
  2. `xcodegen generate` で `PdfShelf.xcodeproj` を生成
  3. `xcodebuild`（`iphoneos` / `Release` / `CODE_SIGNING_ALLOWED=NO`）で `.app` をビルドし、`Payload/PdfShelf.app` から署名なし `PdfShelf.ipa` を作成
  4. AltStore / SideStore 互換の `source.json` を生成
  5. `main` ブランチ実行時に GitHub Releases の `ios-latest` タグへ `PdfShelf.ipa`、`source.json`、`app-icon.png` を自動公開
- 詳細な実機導入・7 日自動更新手順は [ios-setup-guide.md](./ios-setup-guide.md) を参照。

ビルドと並行して、`screenshots` ジョブは iPhone と iPad の撮影を別々のランナーで並列実行する。片方が失敗してももう片方は続行する。`PdfShelfUITests` は `--ui-test-demo` で起動ごとに一時領域にサンプル3冊を生成し、本棚・閲覧・目次・本文検索・しおり・設定と、`--ui-test-dark` を加えた本棚・閲覧の計8画面を撮影する。PNG は `PdfShelf-Screenshots-iPhone` と `PdfShelf-Screenshots-iPad` に分けて保存する。配信は従来どおり `build` の成功だけに依存する。

### 6.1 ビルド設定と成果物

- SwiftPM は tools 5.9 を使用する。XcodeGen で `SWIFT_VERSION: "5.0"` と `PdfShelf` スキームを定義する。ビルドは macOS（35分）、公開は Ubuntu（10分）で実行し、配信処理は直列化する。`Info.plist` は XcodeGen が生成する。
- バージョンは `1.0.<実行番号>`、ビルド番号は実行番号。PR では成果物を Actions に保存する。main への push と手動実行では、IPA、ソース JSON、アイコンを固定タグ `ios-latest` のリリースに公開する。手動実行では選択したブランチのビルドが配信される。
- アイコンを再生成する場合は Pillow のある環境で `python ios/generate-icon.py` を実行する。アプリ本体や CI は生成済みの RGB PNG を使う。
