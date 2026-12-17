import Foundation

public struct SteamAppManifest: Sendable, Equatable, Identifiable {
    public let appID: Int
    public let name: String
    public let installDir: String
    public let sizeOnDisk: Int64?

    public var id: Int { appID }

    public init(appID: Int, name: String, installDir: String, sizeOnDisk: Int64? = nil) {
        self.appID = appID
        self.name = name
        self.installDir = installDir
        self.sizeOnDisk = sizeOnDisk
    }
}

public struct SteamManifestParser: Sendable {
    public init() {}

    /// Parses top-level key/value pairs from a Valve KeyValues (`appmanifest_*.acf`) file.
    public func parse(contents: String) -> SteamAppManifest? {
        var values: [String: String] = [:]
        var depth = 0

        for rawLine in contents.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "{" {
                depth += 1
                continue
            }
            if line == "}" {
                depth = max(0, depth - 1)
                continue
            }
            guard depth == 1 else { continue }

            let tokens = extractQuotedStrings(from: line)
            if tokens.count == 2 {
                values[tokens[0].lowercased()] = tokens[1]
            }
        }

        guard let appIDString = values["appid"],
              let appID = Int(appIDString),
              let name = values["name"],
              let installDir = values["installdir"] else {
            return nil
        }

        let size = values["sizeondisk"].flatMap(Int64.init)
        return SteamAppManifest(appID: appID, name: name, installDir: installDir, sizeOnDisk: size)
    }

    public func scanSteamAppsDirectory(_ steamAppsURL: URL) -> [SteamAppManifest] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: steamAppsURL,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }

        return files
            .filter { $0.lastPathComponent.hasPrefix("appmanifest_") && $0.pathExtension == "acf" }
            .compactMap { url -> SteamAppManifest? in
                guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                return parse(contents: content)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func extractQuotedStrings(from line: String) -> [String] {
        var results: [String] = []
        var current = ""
        var inQuotes = false
        var escaped = false

        for char in line {
            if escaped {
                current.append(char)
                escaped = false
                continue
            }
            if char == "\\" && inQuotes {
                escaped = true
                continue
            }
            if char == "\"" {
                if inQuotes {
                    results.append(current)
                    current = ""
                }
                inQuotes.toggle()
            } else if inQuotes {
                current.append(char)
            }
        }

        return results
    }
}
