import Foundation
import CryptoKit

public struct PackageDependencyDirective: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case localPath(String)
        case remoteURL(url: String, version: String)
    }

    public let source: Source
    public let explicitProductName: String?

    public init(source: Source, explicitProductName: String? = nil) {
        self.source = source
        self.explicitProductName = explicitProductName
    }

    /// Package identity name derived from path or repository URL.
    public var packageName: String {
        switch source {
        case .localPath(let path):
            return URL(fileURLWithPath: path).lastPathComponent
        case .remoteURL(let url, _):
            let last = URL(string: url)?.lastPathComponent ?? url
            return last.hasSuffix(".git") ? String(last.dropLast(4)) : last
        }
    }

    public var productName: String {
        explicitProductName ?? packageName
    }
}

public enum PackageDependencyResolver {
    /// Parses directives of the form:
    ///   // package: /path/to/LocalPackage
    ///   // package: /path/to/LocalPackage product: MyProduct
    ///   // package: https://github.com/apple/swift-algorithms.git @ 1.2.0 product: Algorithms
    public static func parseDirectives(from source: String) -> [PackageDependencyDirective] {
        var results: [PackageDependencyDirective] = []
        let lines = source.components(separatedBy: "\n")

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.lowercased().hasPrefix("// package:") else { continue }
            let body = trimmed.dropFirst("// package:".count).trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty else { continue }

            // Extract optional `product: Foo`
            var remainder = String(body)
            var explicitProduct: String? = nil
            if let prodRange = remainder.range(of: "product:", options: .caseInsensitive) {
                let prodValue = remainder[prodRange.upperBound...].trimmingCharacters(in: .whitespaces)
                if !prodValue.isEmpty {
                    explicitProduct = prodValue.components(separatedBy: .whitespaces).first
                }
                remainder = String(remainder[..<prodRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            }

            if remainder.hasPrefix("https://") || remainder.hasPrefix("git@") {
                // Search backwards for version separator `@` after any `git@` prefix
                let searchStart = remainder.hasPrefix("git@")
                    ? remainder.index(remainder.startIndex, offsetBy: 4)
                    : remainder.startIndex
                let urlPart: String
                let verPart: String
                if let atRange = remainder.range(of: "@", options: .backwards, range: searchStart..<remainder.endIndex) {
                    urlPart = String(remainder[..<atRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    verPart = String(remainder[atRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                } else {
                    urlPart = remainder
                    verPart = "1.0.0"
                }
                let finalVersion = verPart.isEmpty ? "1.0.0" : verPart
                guard isSafeManifestValue(urlPart),
                      isSafeVersionString(finalVersion),
                      explicitProduct.map(isSafeIdentifier) ?? true else {
                    continue
                }
                results.append(
                    PackageDependencyDirective(
                        source: .remoteURL(url: urlPart, version: finalVersion),
                        explicitProductName: explicitProduct
                    )
                )
            } else if remainder.hasPrefix("http://") {
                // Disallow plaintext HTTP package URLs to prevent MITM tampering
                continue
            } else {
                let expanded = (remainder as NSString).expandingTildeInPath
                guard isSafeManifestValue(expanded),
                      explicitProduct.map(isSafeIdentifier) ?? true else {
                    continue
                }
                results.append(
                    PackageDependencyDirective(
                        source: .localPath(expanded),
                        explicitProductName: explicitProduct
                    )
                )
            }
        }

        return results
    }

    private static func isSafeManifestValue(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let forbidden = CharacterSet(charactersIn: "\"\\\n\r\0")
        return value.rangeOfCharacter(from: forbidden) == nil
    }

    private static func isSafeVersionString(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let allowed = CharacterSet(charactersIn: "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.-+")
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func isSafeIdentifier(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let allowed = CharacterSet(charactersIn: "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-")
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func escapeSwiftStringLiteral(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
    }

    /// Generates a Package.swift manifest for running a playground script with declared package dependencies.
    public static func generateManifest(for directives: [PackageDependencyDirective]) -> String {
        let depLines = directives.map { dir -> String in
            switch dir.source {
            case .localPath(let path):
                let safePath = escapeSwiftStringLiteral(path)
                return "        .package(path: \"\(safePath)\")"
            case .remoteURL(let url, let version):
                let safeURL = escapeSwiftStringLiteral(url)
                let safeVer = escapeSwiftStringLiteral(version)
                return "        .package(url: \"\(safeURL)\", from: \"\(safeVer)\")"
            }
        }.joined(separator: ",\n")

        let targetDepLines = directives.map { dir -> String in
            let safeProduct = escapeSwiftStringLiteral(dir.productName)
            let safePackage = escapeSwiftStringLiteral(dir.packageName)
            return "                .product(name: \"\(safeProduct)\", package: \"\(safePackage)\")"
        }.joined(separator: ",\n")

        return """
        // swift-tools-version: 6.0
        import PackageDescription

        let package = Package(
            name: "SwiftPaneRunner",
            platforms: [.macOS("26.0")],
            dependencies: [
        \(depLines)
            ],
            targets: [
                .executableTarget(
                    name: "SwiftPaneRunner",
                    dependencies: [
        \(targetDepLines)
                    ],
                    path: "Sources"
                )
            ]
        )
        """
    }

    /// Returns a stable cache directory URL keyed by the dependency manifest so resolved packages are reused.
    public static func workspaceDirectory(
        for directives: [PackageDependencyDirective],
        under packagesCacheRoot: URL
    ) -> URL {
        let manifest = generateManifest(for: directives)
        let digest = SHA256.hash(data: Data(manifest.utf8))
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return packagesCacheRoot.appendingPathComponent("Pkg_\(hex)", isDirectory: true)
    }
}
