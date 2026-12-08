import Foundation

public struct WorkProject: Identifiable, Equatable, Codable {
    public var id: String
    public var name: String
    public var position: Int
    public var createdAt: Date
    public init(id: String = UUID().uuidString, name: String, position: Int = 0, createdAt: Date = Date()) {
        self.id = id; self.name = name; self.position = position; self.createdAt = createdAt
    }
}

public struct WorkColumn: Identifiable, Equatable, Codable {
    public var id: String
    public var projectID: String
    public var name: String
    public var position: Int
    public var isCompleted: Bool
    public init(id: String = UUID().uuidString, projectID: String, name: String, position: Int = 0, isCompleted: Bool = false) {
        self.id = id; self.projectID = projectID; self.name = name; self.position = position; self.isCompleted = isCompleted
    }
}

public struct WorkCard: Identifiable, Equatable, Codable {
    public var id: String
    public var projectID: String
    public var columnID: String
    public var title: String
    public var body: String
    public var labels: [String]
    public var dueDate: Date?
    public var isArchived: Bool
    public var position: Int
    public var createdAt: Date
    public var updatedAt: Date
    public init(id: String = UUID().uuidString, projectID: String, columnID: String, title: String, body: String = "", labels: [String] = [], dueDate: Date? = nil, isArchived: Bool = false, position: Int = 0, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.projectID = projectID; self.columnID = columnID; self.title = title; self.body = body; self.labels = labels; self.dueDate = dueDate; self.isArchived = isArchived; self.position = position; self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

public struct WorkComment: Identifiable, Equatable, Codable {
    public var id: String
    public var cardID: String
    public var body: String
    public var createdAt: Date
    public var updatedAt: Date
    public init(id: String = UUID().uuidString, cardID: String, body: String, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.cardID = cardID; self.body = body; self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

public struct CheckItem: Identifiable, Equatable, Codable {
    public var id: String
    public var cardID: String
    public var title: String
    public var isCompleted: Bool
    public var position: Int
    public init(id: String = UUID().uuidString, cardID: String, title: String, isCompleted: Bool = false, position: Int = 0) {
        self.id = id; self.cardID = cardID; self.title = title; self.isCompleted = isCompleted; self.position = position
    }
}

public struct CardAttachment: Identifiable, Equatable, Codable {
    public var id: String
    public var cardID: String
    public var commentID: String?
    public var originalName: String
    public var relativePath: String
    public var createdAt: Date
    public init(id: String = UUID().uuidString, cardID: String, commentID: String? = nil, originalName: String, relativePath: String, createdAt: Date = Date()) {
        self.id = id; self.cardID = cardID; self.commentID = commentID; self.originalName = originalName; self.relativePath = relativePath; self.createdAt = createdAt
    }
}

public struct WorkSnapshot {
    public var projects: [WorkProject]
    public var columns: [WorkColumn]
    public var cards: [WorkCard]
    public init(projects: [WorkProject], columns: [WorkColumn], cards: [WorkCard]) {
        self.projects = projects; self.columns = columns; self.cards = cards
    }
}

public struct CardDetail {
    public var card: WorkCard
    public var comments: [WorkComment]
    public var checklist: [CheckItem]
    public var attachments: [CardAttachment]
    public init(card: WorkCard, comments: [WorkComment], checklist: [CheckItem], attachments: [CardAttachment]) {
        self.card = card; self.comments = comments; self.checklist = checklist; self.attachments = attachments
    }
}

public enum WorkError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case let .message(message) = self { return message }; return nil }
}
