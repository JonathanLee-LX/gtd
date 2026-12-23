import Foundation

struct UserProfile: Codable, Hashable {
    var id: String
    var email: String
    var name: String
}

struct MeResponse: Codable {
    var user: UserProfile
    var source: String
}

struct HealthResponse: Codable {
    var ok: Bool
    var signupEnabled: Bool
    var passkeyRpId: String?
    var googleEnabled: Bool?
}

struct SocialSignInStart: Codable {
    var url: String
    var redirect: Bool?
}

struct Tag: Codable, Hashable, Identifiable {
    var id: String
    var name: String
}

struct Project: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var color: String?
    var isInbox: Bool
    var archivedAt: String?
    var sortOrder: Int
}

struct TaskItem: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var notes: String?
    var status: String
    var priority: String
    var dueAt: String?
    var startAt: String?
    var waitingOn: String?
    var projectId: String
    var projectName: String
    var parentId: String?
    var source: String?
    var createdAt: String
    var updatedAt: String
    var completedAt: String?
    var deletedAt: String?
    var tags: [Tag]
}

struct ActivityItem: Codable, Hashable, Identifiable {
    var id: String
    var actorType: String
    var action: String
    var summary: String
    var createdAt: String
}

struct AttachmentItem: Codable, Hashable, Identifiable {
    var id: String
    var taskId: String
    var kind: String
    var fileName: String?
    var mime: String?
    var size: Int?
    var contentUrl: String
    var createdAt: String
}

struct AttachmentUsage: Codable, Hashable {
    var count: Int
    var bytes: Int
}

struct AttachmentListResponse: Codable {
    var items: [AttachmentItem]
    var usage: AttachmentUsage
}

struct UploadTicket: Codable {
    var uploadId: String
    var uploadUrl: String
    var headers: [String: String]
    var kind: String
    var expiresAt: String
}

struct TaskDraft: Codable, Hashable {
    var title: String
    var notes: String?
    var status: String
    var priority: String
    var dueAt: String?
    var waitingOn: String?
    var tagNames: [String]
}

struct DraftRow: Identifiable, Hashable {
    let id: UUID
    var draft: TaskDraft

    init(draft: TaskDraft) {
        self.id = UUID()
        self.draft = draft
    }
}

struct APIToken: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var prefix: String
    var createdAt: String
    var revokedAt: String?
    var lastUsedAt: String?
}

struct CreatedToken: Codable {
    var id: String
    var name: String
    var token: String
    var prefix: String
    var createdAt: String
}

struct NotificationSettings: Codable, Hashable {
    var enabled: Bool
    var digestTime: String
    var tomorrowEnabled: Bool
    var tomorrowTime: String
    var includeOverdue: Bool
    var timeZone: String
    var saved: Bool
    var subscriptionCount: Int
    var vapidPublicKey: String?
}

struct ItemList<T: Codable>: Codable {
    var items: [T]
}

struct TaskPage: Codable {
    var items: [TaskItem]
    var nextCursor: String?
}

struct FocusPage: Codable {
    var today: String
    var items: [TaskItem]
}

struct TaskEnvelope: Codable {
    var task: TaskItem
}

struct ProjectEnvelope: Codable {
    var project: Project
}

struct TagEnvelope: Codable {
    var tag: Tag
}

struct AttachmentEnvelope: Codable {
    var attachment: AttachmentItem
}

struct DraftList: Codable {
    var tasks: [TaskDraft]
}

struct APIErrorBody: Codable {
    var error: String?
    var message: String?
    var code: String?
}

enum TaskStatus: String, CaseIterable, Identifiable {
    case inbox, next, waiting, scheduled, someday, completed, cancelled
    var id: String { rawValue }

    var label: String {
        switch self {
        case .inbox: "收件箱"
        case .next: "下一步"
        case .waiting: "等待"
        case .scheduled: "已安排"
        case .someday: "将来"
        case .completed: "已完成"
        case .cancelled: "已取消"
        }
    }
}

enum TaskPriority: String, CaseIterable, Identifiable {
    case none, p1, p2, p3
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: "无"
        case .p1: "P1 紧急"
        case .p2: "P2 高"
        case .p3: "P3 普通"
        }
    }
}

enum InboxAction: String {
    case next, waiting, someday, discard
}
