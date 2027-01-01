import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// A value copy of the diary, rendered only when the user picks a share target.
struct DiaryExport: Sendable {
    struct Item: Codable, Equatable, Sendable {
        var id: UUID
        var createdAt: Date
        var editedAt: Date?
        var transcript: String
        var summary: String?
        var question: String?
        var mood: String?
        var tags: [String]
    }

    let items: [Item]

    @MainActor init(_ entries: [Entry]) {
        items = entries.sorted { $0.createdAt < $1.createdAt }.map {
            Item(id: $0.id, createdAt: $0.createdAt, editedAt: $0.editedAt, transcript: $0.transcript,
                 summary: $0.summary, question: $0.question, mood: $0.mood?.rawValue, tags: $0.tags)
        }
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(items)
    }

    func markdown(timeZone: TimeZone = .current) -> String {
        let style = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: timeZone)
            .year().month().day().time(includingFractionalSeconds: false)
        return items.map { item in
            var parts = ["## \(item.createdAt.formatted(style))"]
            if let mood = item.mood.flatMap(Mood.init) { parts.append("*\(String(localized: mood.title))*") }
            parts.append(item.transcript)
            if let summary = item.summary { parts.append("> \(summary)") }
            if let question = item.question { parts.append("**\(question)**") }
            if !item.tags.isEmpty { parts.append(item.tags.map { "#\($0)" }.joined(separator: " ")) }
            return parts.joined(separator: "\n\n")
        }.joined(separator: "\n\n") + "\n"
    }
}

struct JSONExport: Transferable {
    let diary: DiaryExport
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try $0.diary.json() }
            .suggestedFileName("nibhrito.json")
    }
}

struct MarkdownExport: Transferable {
    let diary: DiaryExport
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText) {
            Data($0.diary.markdown().utf8)
        }
        .suggestedFileName("nibhrito.md")
    }
}
