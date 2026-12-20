import Foundation

struct VisitAPI {
    let baseURL: URL
    let send: (URLRequest) async throws -> Int

    struct Upload: Codable {
        let id: UUID
        let date: Date
        let shop: String
        let outcome: String
        let note: String
        let photo: Data?
    }

    enum Failure: Error, Equatable {
        case unconfirmed(Int)
    }

    func upload(_ visit: Visit) async throws {
        let url = baseURL.appending(path: "visits").appending(path: visit.id.uuidString)
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        request.httpBody = try encoder.encode(Upload(id: visit.id, date: visit.date, shop: visit.shop,
                                                    outcome: visit.outcome, note: visit.note, photo: visit.photo))
        let status = try await send(request)
        // 202 only confirms acceptance for processing, not durable storage.
        guard [200, 201, 204].contains(status) else { throw Failure.unconfirmed(status) }
    }

    static let mockURL = URL(string: "https://offlinefirst.invalid/v1")!

    static func mock(directory: URL, offline: Bool) -> VisitAPI {
        VisitAPI(baseURL: mockURL) { request in
            try await Task.sleep(for: .milliseconds(350))
            guard !offline else { throw URLError(.notConnectedToInternet) }
            guard let url = request.url, let id = UUID(uuidString: url.lastPathComponent),
                  url == mockURL.appending(path: "visits").appending(path: id.uuidString),
                  request.httpMethod == "PUT", let body = request.httpBody else { return 400 }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try body.write(to: directory.appending(path: id.uuidString), options: .atomic)
            return 204
        }
    }
}
