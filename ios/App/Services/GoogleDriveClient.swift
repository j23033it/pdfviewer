import Foundation
import PdfShelfCore

enum FileVerificationResult: Equatable, Sendable { case verified, missingOrInvalid }

actor GoogleDriveClient {
    enum Failure: Error { case http(Int), invalidResponse }
    private struct Item: Decodable { let id: String }
    private struct Listing: Decodable { let files: [Item]; let nextPageToken: String? }
    private let auth: GoogleAuthService
    private let api = "https://www.googleapis.com/drive/v3/files"
    private let upload = "https://www.googleapis.com/upload/drive/v3/files"
    private let network = URLSession(configuration: .ephemeral)
    private var folders: [String: String] = [:]
    private var libraryID: String?
    private var etag: String?
    private var modifiedTime: String?
    private var snapshot: Data?

    init(auth: GoogleAuthService) { self.auth = auth }

    private func request(_ path: String, method: String = "GET", body: Data? = nil,
                         type: String = "application/json") throws -> URLRequest {
        guard let url = URL(string: path), url.scheme == "https", url.host == "www.googleapis.com" else {
            throw Failure.invalidResponse
        }
        var result = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        result.httpMethod = method
        result.httpBody = body
        if body != nil { result.setValue(type, forHTTPHeaderField: "Content-Type") }
        return result
    }

    private func perform<T>(_ original: URLRequest, accepting: [Int] = [],
                            run: (URLRequest) async throws -> (T, URLResponse)) async throws -> (T, HTTPURLResponse) {
        var rejected: String?
        while true {
            try Task.checkCancellation()
            let token = try await auth.token(rejected: rejected)
            var request = original
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            let (value, response) = try await run(request)
            guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
            if http.statusCode == 401 && rejected == nil { rejected = token; continue }
            guard (200...299).contains(http.statusCode) || accepting.contains(http.statusCode) else {
                throw Failure.http(http.statusCode)
            }
            return (value, http)
        }
    }

    private func send(_ request: URLRequest, accepting: [Int] = []) async throws -> (Data, HTTPURLResponse) {
        try await perform(request, accepting: accepting) { try await network.data(for: $0) }
    }

    private func find(_ role: String, parent: String?, folder: Bool = false) async throws -> String? {
        try await findAll(role, parent: parent, folder: folder).first
    }

    private func findAll(_ role: String, parent: String?, folder: Bool = false) async throws -> [String] {
        var query = "trashed = false and appProperties has { key='pdfShelfRole' and value='\(role)' }"
        if let parent { query += " and '\(parent)' in parents" }
        if folder { query += " and mimeType = 'application/vnd.google-apps.folder'" }
        var url = URLComponents(string: api)!
        let fields = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "orderBy", value: "createdTime"),
                      URLQueryItem(name: "fields", value: "nextPageToken,files(id)")]
        var token: String?
        var ids: [String] = []
        repeat {
            url.queryItems = fields
            if let token { url.queryItems?.append(URLQueryItem(name: "pageToken", value: token)) }
            let (data, _) = try await send(URLRequest(url: url.url!, cachePolicy: .reloadIgnoringLocalCacheData))
            let page = try JSONDecoder().decode(Listing.self, from: data)
            ids.append(contentsOf: page.files.map(\.id))
            token = page.nextPageToken
        } while token != nil
        return ids
    }

    private func modification(_ id: String) async throws -> String {
        struct Version: Decodable { let modifiedTime: String }
        let (data, _) = try await send(request(media(id) + "?fields=modifiedTime"))
        return try JSONDecoder().decode(Version.self, from: data).modifiedTime
    }

    private func sendVerification(_ query: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            do { return try await send(query, accepting: [404]) }
            catch {
                try await backoff(error, attempt: attempt)
                attempt += 1
            }
        }
    }

    func findVerifiedPDF(bookID: UUID, bytes: Int64) async throws -> String? {
        let parent = try await folder("books")
        for id in try await findAll("pdf-\(bookID)", parent: parent) {
            if try await verifyFile(fileID: id, expectedBytes: bytes) == .verified { return id }
        }
        return nil
    }

    func verifyFile(fileID: String, expectedBytes: Int64?) async throws -> FileVerificationResult {
        struct Info: Decodable { let id: String; let trashed: Bool; let size: String? }
        let query = try request(media(fileID) + "?fields=id,trashed,size")
        let (data, response) = try await sendVerification(query)
        if response.statusCode == 404 { return .missingOrInvalid }
        let info = try JSONDecoder().decode(Info.self, from: data)
        guard info.id == fileID, !info.trashed else { return .missingOrInvalid }
        if let expectedBytes {
            guard let size = info.size, let bytes = Int64(size) else { throw Failure.invalidResponse }
            if bytes != expectedBytes { return .missingOrInvalid }
        }
        return .verified
    }

    private func metadata(_ name: String, type: String, role: String, parent: String?) throws -> Data {
        var fields: [String: Any] = ["name": name, "mimeType": type, "appProperties": ["pdfShelfRole": role]]
        if let parent { fields["parents"] = [parent] }
        return try JSONSerialization.data(withJSONObject: fields)
    }

    private func folder(_ role: String) async throws -> String {
        if let id = folders[role] { return id }
        let parent: String?
        if role == "root" { parent = nil } else { parent = try await folder("root") }
        if let id = try await find(role, parent: parent, folder: true) {
            folders[role] = id
            return id
        }
        let body = try metadata(role == "root" ? "PDF本棚" : role, type: "application/vnd.google-apps.folder",
                                role: role, parent: parent)
        let (data, _) = try await send(request(api, method: "POST", body: body))
        let id = try JSONDecoder().decode(Item.self, from: data).id
        folders[role] = id
        return id
    }

    private func create(_ name: String, type: String, role: String, parent: String, content: Data) async throws -> String {
        let boundary = UUID().uuidString
        var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
        body.append(try metadata(name, type: type, role: role, parent: parent))
        body.append(Data("\r\n--\(boundary)\r\nContent-Type: \(type)\r\n\r\n".utf8))
        body.append(content)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let (data, _) = try await send(request(upload + "?uploadType=multipart", method: "POST", body: body,
                                               type: "multipart/related; boundary=\(boundary)"))
        return try JSONDecoder().decode(Item.self, from: data).id
    }

    func fetchLibraryData() async throws -> LibraryData {
        folders.removeAll()
        let root = try await folder("root")
        libraryID = try await find("library", parent: root)
        etag = nil
        snapshot = nil
        guard let id = libraryID else { return LibraryData() }
        modifiedTime = try await modification(id)
        let (data, response) = try await send(request(api + "/" + id + "?alt=media"))
        snapshot = data
        etag = response.value(forHTTPHeaderField: "ETag")
        struct Entry: Decodable { let id: UUID }
        struct Inventory: Decodable { let books: [Entry] }
        let decoder = JSONDecoder()
        _ = try decoder.decode(Inventory.self, from: data)
        let library = try decoder.decode(LibraryData.self, from: data)
        guard library.schemaVersion <= 2, Set(library.books.map(\.id)).count == library.books.count,
              library.books.allSatisfy({ $0.pageCount > 0 && $0.bytes >= 0 }) else { throw Failure.invalidResponse }
        return library
    }

    func uploadLibraryData(_ library: LibraryData) async throws {
        var published = library
        published.pendingAssetDeletes = [:]
        let data = try JSONEncoder().encode(published)
        if let id = libraryID {
            // Drive may ignore If-Match. Recheck both the bytes and the server timestamp.
            let (latest, _) = try await send(request(media(id) + "?alt=media"))
            guard latest == snapshot, try await modification(id) == modifiedTime else { throw Failure.http(412) }
            var update = try request(upload + "/" + id + "?uploadType=media", method: "PATCH", body: data)
            update.setValue(etag, forHTTPHeaderField: "If-Match")
            _ = try await send(update)
        } else {
            let root = try await folder("root")
            guard try await find("library", parent: root) == nil else { throw Failure.http(412) }
            libraryID = try await create("library-sync.json", type: "application/json", role: "library",
                                         parent: root, content: data)
        }
    }

    func uploadCover(bookID: UUID, localURL: URL) async throws -> String {
        let parent = try await folder("thumbnails")
        let role = "cover-\(bookID)"
        if let id = try await find(role, parent: parent) { return id }
        let file = try FileHandle(forReadingFrom: localURL)
        defer { try? file.close() }
        guard let data = try file.readToEnd() else { throw Failure.invalidResponse }
        return try await create("\(bookID).jpg", type: "image/jpeg", role: role, parent: parent, content: data)
    }

    private func backoff(_ error: Error, attempt: Int) async throws {
        guard attempt < 3 else { throw error }
        switch error {
        case Failure.http(let status) where status == 429 || (500...599).contains(status): break
        case let url as URLError where [.timedOut, .networkConnectionLost, .notConnectedToInternet,
                                        .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(url.code): break
        default: throw error
        }
        try await Task.sleep(for: .seconds(Int(1) << attempt))
    }

    private func beginUpload(_ id: UUID, parent: String, size: UInt64) async throws -> String {
        let body = try metadata("\(id).pdf", type: "application/pdf", role: "pdf-\(id)", parent: parent)
        var start = try request(upload + "?uploadType=resumable", method: "POST", body: body)
        start.setValue("application/pdf", forHTTPHeaderField: "X-Upload-Content-Type")
        start.setValue(String(size), forHTTPHeaderField: "X-Upload-Content-Length")
        let (_, response) = try await send(start)
        guard let location = response.value(forHTTPHeaderField: "Location") else { throw Failure.invalidResponse }
        _ = try request(location)
        return location
    }

    func uploadPDF(bookID: UUID, localURL: URL, progress: @Sendable (Double) -> Void) async throws -> String {
        let file = try FileHandle(forReadingFrom: localURL)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        guard size > 0, size <= UInt64(Int64.max) else { throw Failure.invalidResponse }
        let saved = PDFStorageManager.uploadSession(bookID)
        var directory = saved.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        var location: String?
        if let sessionFile = try? FileHandle(forReadingFrom: saved) {
            defer { try? sessionFile.close() }
            if let data = try sessionFile.read(upToCount: 64 * 1024) {
                location = try? JSONDecoder().decode(String.self, from: data)
            }
            if location == nil { try FileManager.default.removeItem(at: saved) }
        }
        var offset: UInt64?
        var retries = 0
        var resets = 0
        while true {
            try Task.checkCancellation()
            do {
                guard let session = location else {
                    let parent = try await folder("books")
                    let ids = try await findAll("pdf-\(bookID)", parent: parent)
                    for id in ids {
                        if try await verifyFile(fileID: id, expectedBytes: Int64(size)) == .verified {
                            try? FileManager.default.removeItem(at: saved)
                            progress(1)
                            return id
                        }
                    }
                    let uri = try await beginUpload(bookID, parent: parent, size: size)
                    try Task.checkCancellation()
                    try JSONEncoder().encode(uri).write(to: saved, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    location = uri
                    offset = 0
                    continue
                }
                var put = try request(session, method: "PUT")
                var limit = size
                if let offset {
                    try file.seek(toOffset: offset)
                    guard let chunk = try file.read(upToCount: 8 * 1024 * 1024), !chunk.isEmpty else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    limit = offset + UInt64(chunk.count)
                    put.httpBody = chunk
                    put.setValue("application/pdf", forHTTPHeaderField: "Content-Type")
                    put.setValue("bytes \(offset)-\(limit - 1)/\(size)", forHTTPHeaderField: "Content-Range")
                } else {
                    put.setValue("0", forHTTPHeaderField: "Content-Length")
                    put.setValue("bytes */\(size)", forHTTPHeaderField: "Content-Range")
                }
                let (data, http) = try await send(put, accepting: [308, 400, 404, 410])
                switch http.statusCode {
                case 200, 201:
                    guard limit == size, let item = try? JSONDecoder().decode(Item.self, from: data) else {
                        throw Failure.invalidResponse
                    }
                    try? FileManager.default.removeItem(at: saved)
                    progress(1)
                    return item.id
                case 308:
                    if let range = http.value(forHTTPHeaderField: "Range") {
                        guard range.hasPrefix("bytes=0-"), let last = UInt64(range.dropFirst(8)),
                              last < limit, last + 1 < size, last >= (offset ?? 0) else { throw Failure.invalidResponse }
                        if offset != nil { retries = 0 }
                        offset = last + 1
                        progress(Double(last + 1) / Double(size))
                    } else if offset == nil { offset = 0 }
                    else { throw Failure.invalidResponse }
                default: throw Failure.invalidResponse
                }
            } catch Failure.invalidResponse where location != nil {
                try? FileManager.default.removeItem(at: saved)
                guard resets == 0 else { throw Failure.invalidResponse }
                resets += 1
                location = nil
                offset = nil
            } catch {
                try await backoff(error, attempt: retries)
                retries += 1
                offset = nil
            }
        }
    }

    private func media(_ id: String) throws -> String {
        guard id.range(of: #"^[A-Za-z0-9_-]+\z"#, options: .regularExpression) != nil else {
            throw Failure.invalidResponse
        }
        return api + "/" + id
    }

    func downloadCover(fileID: String, to target: URL) async throws {
        try await downloadPDF(fileID: fileID, to: target) { _ in }
    }

    func downloadPDF(fileID: String, to target: URL, expectedBytes: Int64? = nil,
                     progress: @escaping @Sendable (Double) -> Void) async throws {
        let manager = FileManager.default
        try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        var temp = target.appendingPathExtension("tmp")
        var retries = 0
        var reset = false
        while true {
            try Task.checkCancellation()
            do {
                let attributes = try? manager.attributesOfItem(atPath: temp.path)
                let existing = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                let resume = existing > 0 && existing < (expectedBytes ?? 0)
                var get = try request(media(fileID) + "?alt=media")
                get.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                if resume { get.setValue("bytes=\(existing)-", forHTTPHeaderField: "Range") }
                let (stream, http) = try await perform(get, accepting: [416]) { try await network.bytes(for: $0) }
                if http.statusCode == 416 && resume && !reset {
                    try manager.removeItem(at: temp)
                    reset = true
                    continue
                }
                try Task.checkCancellation()
                var count: Int64 = 0
                if http.statusCode == 206 {
                    guard resume, let expectedBytes,
                          http.value(forHTTPHeaderField: "Content-Range") == "bytes \(existing)-\(expectedBytes - 1)/\(expectedBytes)" else {
                        throw Failure.invalidResponse
                    }
                    count = existing
                } else if http.statusCode == 200 {
                    try Data().write(to: temp, options: .atomic)
                } else { throw Failure.invalidResponse }
                var flags = URLResourceValues()
                flags.isExcludedFromBackup = true
                try temp.setResourceValues(flags)
                let total = expectedBytes ?? http.expectedContentLength
                let handle = try FileHandle(forWritingTo: temp)
                do {
                    defer { try? handle.close() }
                    try handle.seek(toOffset: UInt64(count))
                    var buffer = Data()
                    var previous = count
                    let start = count
                    var time = Date()
                    for try await byte in stream {
                        if count == start { retries = 0 }
                        buffer.append(byte)
                        count += 1
                        if buffer.count >= 262144 {
                            try Task.checkCancellation()
                            try handle.write(contentsOf: buffer)
                            buffer.removeAll(keepingCapacity: true)
                        }
                        if total > 0 && (count - previous >= max(1, total / 100) ||
                            (count % 1024 == 0 && Date().timeIntervalSince(time) >= 0.1)) {
                            time = Date()
                            previous = count
                            progress(min(1, Double(count) / Double(total)))
                        }
                    }
                    try handle.write(contentsOf: buffer)
                    try handle.synchronize()
                }
                guard count > 0, total < 0 || count == total else { throw URLError(.networkConnectionLost) }
                try Task.checkCancellation()
                try manager.moveItem(at: temp, to: target)
                progress(1)
                return
            } catch {
                try await backoff(error, attempt: retries)
                retries += 1
            }
        }
    }

    func deleteFile(fileID: String) async throws {
        _ = try await send(request(media(fileID), method: "DELETE"), accepting: [404])
    }

    // Only remove app-created files belonging to this exact book.
    func deleteAssets(for id: UUID, recorded: Set<String>) async throws {
        var files = recorded
        for (role, directory) in [("pdf", "books"), ("cover", "thumbnails")] {
            let parent = try await folder(directory)
            files.formUnion(try await findAll("\(role)-\(id)", parent: parent))
        }
        // Recorded IDs may come from a synced JSON file. Check ownership before deletion.
        struct Asset: Decodable { let appProperties: [String: String]? }
        for file in files {
            let (data, response) = try await send(request(media(file) + "?fields=appProperties"), accepting: [404])
            if response.statusCode == 404 { continue }
            let role = try JSONDecoder().decode(Asset.self, from: data).appProperties?["pdfShelfRole"]
            guard role == "pdf-\(id)" || role == "cover-\(id)" else { continue }
            try await deleteFile(fileID: file)
        }
    }
}
