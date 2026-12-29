# AGENTS.md（pdfviewer プロジェクトルール）

このリポジトリは、自分専用の iPhone / iPad 向け日本語 PDF 本棚アプリ「PDF本棚」のソースコードを管理する。

## 開発・運用の前提
- 開発環境は Windows（Mac なし）。iOS アプリのビルドおよび配布は GitHub Actions（`macos-latest`）で行う。
- Apple Developer Program には加入せず、署名なし `.ipa` と SideStore カスタムソース（`source.json`）を GitHub Releases の `ios-latest` タグで配信する。
- 署名証明書、Apple ID、ペアリングファイル等の機密情報はリポジトリにも Releases にも絶対に置かない。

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

## ドキュメント
- 設計書：`docs/design.md`
- iOS 導入・7 日自動更新手順：`docs/ios-setup-guide.md`
- 仕様や構成を変更した場合は、同じコミットで関連ドキュメントも更新する。
