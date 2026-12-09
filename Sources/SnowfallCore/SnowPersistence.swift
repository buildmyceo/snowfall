import Foundation

public final class SnowPersistence {
    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let dir = appSupport.appendingPathComponent("Snowfall", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("snowmen.json")
        }
    }

    public func load() -> SnowPersistencePayload {
        guard let data = try? Data(contentsOf: fileURL) else {
            return SnowPersistencePayload()
        }
        return (try? JSONDecoder().decode(SnowPersistencePayload.self, from: data)) ?? SnowPersistencePayload()
    }

    public func save(_ payload: SnowPersistencePayload) {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let data = try encoder.encode(payload)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            // Non-fatal persistence error
        }
    }
}
