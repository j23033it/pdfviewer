# AGENTS.md（pdfviewer プロジェクトルール）

このリポジトリは、自分専用の iPhone / iPad 向け日本語 PDF 本棚アプリ「PDF本棚」のソースコードを管理する。

## 開発・運用の前提
- Windows（Mac なし）で開発する。Apple Developer Program に加入し、GitHub Actions（`macos-latest`）で署名ビルドして TestFlight で配信する。配布経路は TestFlight に限定する。
- 署名証明書（`.p12`）・パスワード・プロビジョニングプロファイル・App Store Connect API 鍵（`.p8`）は GitHub Secrets、Google OAuth トークンは iOS Keychain で管理する。機密情報はリポジトリ・Releases・成果物・ログに残さない。

## 絶対に守る設計制約
1. **PDF ファイルへの書き込み禁止**：インポートした PDF ファイル本体には一切書き込まない（注釈・しおり・メタデータ変更の書き戻しをしない）。しおり・閲覧位置・開き方向・表示モードなどの設定はすべてアプリ側の JSON ストアに保存する。
2. **大容量 OCR PDF（500MB 以上）対応**：
   - `Data(contentsOf:)` や `PDFDocument(data:)` で PDF 全体をメモリに読み込まない。
   - ファイル取り込みはチャンク単位のストリーミングコピーで行い、進捗を通知しつつメインスレッドをブロックしない。
   - 本文検索はバックグラウンドでページ単位に `autoreleasepool` を使って走査し、キャンセル可能かつ逐次結果を返す。
   - 表紙サムネイルはディスクにキャッシュし、本棚画面で PDF 本体を毎回開かない。
3. **XcodeGen によるプロジェクト管理**：`ios/project.yml` を正本とし、`.xcodeproj` は生成物として Git 管理しない。
4. **日本語 UI と触覚フィードバック**：すべての画面文言は自然な日本語とし、設定で ON/OFF 可能な触覚フィードバック（Haptics）を適所に組み込む。
5. **外部依存最小化**：Apple 標準フレームワーク（SwiftUI / PDFKit / UIKit / UniformTypeIdentifiers / Foundation）中心で構成し、外部パッケージへの依存を増やさない。
6. **Google Drive 同期**：外部 SDK を使わず、`ASWebAuthenticationSession`、`URLSession`、`CryptoKit`、`Security` で実装する。PDF は変更せず、8 MiB チャンクの Resumable Upload とオンデマンドダウンロードを使う。同期済み PDF の端末キャッシュ解放と全端末からの削除を区別する。

## ドキュメント
- 設計書：`docs/design.md`
- TestFlight 導入・自動配信・同期手順：`docs/ios-setup-guide.md`
- 仕様や構成を変更した場合は、同じコミットで関連ドキュメントも更新する。
