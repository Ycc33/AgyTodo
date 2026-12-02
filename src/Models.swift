import Foundation
import SwiftUI

enum TodoPriority: String, Codable, CaseIterable, Identifiable {
    case urgent
    case high
    case medium
    case low
    case none

    var id: String { rawValue }

    var sortOrder: Int {
        switch self {
        case .urgent: return 0
        case .high: return 1
        case .medium: return 2
        case .low: return 3
        case .none: return 4
        }
    }

    var label: String {
        switch self {
        case .urgent: return "紧急"
        case .high: return "高"
        case .medium: return "中"
        case .low: return "低"
        case .none: return "普通"
        }
    }

    var color: Color {
        switch self {
        case .urgent: return Color(red: 0.94, green: 0.31, blue: 0.31)
        case .high: return Color(red: 0.96, green: 0.60, blue: 0.19)
        case .medium: return Color(red: 0.25, green: 0.63, blue: 0.98)
        case .low: return Color(red: 0.56, green: 0.62, blue: 0.68)
        case .none: return Color.secondary
        }
    }
}

struct ChecklistItem: Codable, Identifiable, Equatable {
    var id: String
    var text: String
    var done: Bool
}

struct ExternalLink: Codable, Identifiable, Equatable {
    var id: String { "\(title)|\(url)" }
    var title: String
    var url: String
}

struct TodoItem: Codable, Identifiable, Equatable {
    var id: String
    var project: String
    var title: String
    var priority: TodoPriority
    var completed: Bool
    var summary: String
    var checklist: [ChecklistItem]
    var notes: String
    var conversationId: String
    var conversationTitle: String
    var externalLinks: [ExternalLink]
    var tags: [String]
    var createdAt: String
    var updatedAt: String

    var doneCheckCount: Int {
        checklist.filter(\.done).count
    }
}

struct TodoFile: Codable {
    var version: Int
    var items: [TodoItem]
}

enum WindowMode: String, CaseIterable {
    case desktop
    case floating
    case normal

    var title: String {
        switch self {
        case .desktop: return "贴桌面层"
        case .floating: return "始终置顶"
        case .normal: return "普通窗口"
        }
    }

    var symbolName: String {
        switch self {
        case .desktop: return "rectangle.on.rectangle.angled"
        case .floating: return "pin.fill"
        case .normal: return "macwindow"
        }
    }

    var next: WindowMode {
        switch self {
        case .desktop: return .floating
        case .floating: return .normal
        case .normal: return .desktop
        }
    }
}

enum ProjectStyle {
    private static let palette: [Color] = [
        Color(red: 0.31, green: 0.65, blue: 0.99),
        Color(red: 0.95, green: 0.60, blue: 0.29),
        Color(red: 0.15, green: 0.71, blue: 0.81),
        Color(red: 0.92, green: 0.34, blue: 0.34),
        Color(red: 0.66, green: 0.45, blue: 0.96),
        Color(red: 0.24, green: 0.76, blue: 0.52),
        Color(red: 0.96, green: 0.76, blue: 0.22),
        Color(red: 0.91, green: 0.42, blue: 0.73),
    ]

    static func color(for project: String, index: Int? = nil) -> Color {
        if let idx = index, idx >= 0 {
            return palette[idx % palette.count]
        }
        var hash: UInt64 = 5381
        for b in project.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(b)
        }
        return palette[Int(hash % UInt64(palette.count))]
    }
}
