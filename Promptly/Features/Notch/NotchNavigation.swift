import Foundation

/// Folder topics follow database IDs. Workflow topics use the source library's
/// tags so importing recipes does not add another level to the folder tree.
struct NotchTopic: Identifiable {
    let id: String
    let title: String
    let folderIDs: Set<String>?
    var shortTitle: String {
        switch title {
        case "目标与规划": "规划"
        case "判断与决策": "判断"
        case "方法与协作": "协作"
        case "推进与复盘": "推进"
        case "科研验证", "科研与判别": "科研"
        case "表达与交付": "表达"
        case "启动与澄清": "启动"
        case "接手与协作": "接手"
        case "设计与开发": "开发"
        case "验收与交付": "验收"
        case "复盘与成本": "复盘"
        case "作业帮": "作业"
        default: title
        }
    }
}

struct NotchNavigation {
    private static let common = "常用指令"
    private static let workflow = "项目工作流"
    private static let stages = ["启动与澄清", "接手与协作", "科研与判别", "设计与开发", "验收与交付", "复盘与成本"]
    private var children: [String?: [Folder]] = [:]
    private var rootFolders = Set<String>()
    private(set) var roots: [Folder] = []
    private(set) var topics: [NotchTopic] = []
    private(set) var rootID: String?
    private(set) var topicID: String?
    private var topic: NotchTopic?

    init(folders: [Folder]) {
        refresh(folders: folders)
        selectRoot(roots.first { $0.name == Self.common }?.id)
    }

    mutating func refresh(folders: [Folder]) {
        let selectedTopic = topicID
        children = Dictionary(grouping: folders, by: \.parentId)
        let top = children[nil, default: []]
        roots = [Self.common, Self.workflow].compactMap { name in top.first { $0.name == name } }
        selectRoot(rootID)
        selectTopic(selectedTopic)
    }

    mutating func selectRoot(_ id: String?) {
        let root = roots.first { $0.id == id }
        rootID = root?.id
        rootFolders.removeAll()
        topics.removeAll()
        selectTopic(nil)
        guard let root else { return }
        rootFolders = descendants(of: root.id)
        if root.name == Self.workflow {
            topics = Self.stages.map { NotchTopic(id: "tag:" + $0, title: $0, folderIDs: nil) }
        }
        for child in children[root.id, default: []] {
            topics.append(NotchTopic(id: child.id, title: child.name, folderIDs: descendants(of: child.id)))
        }
    }

    mutating func selectTopic(_ id: String?) {
        topic = topics.first { $0.id == id }
        topicID = topic?.id
    }

    func includes(_ prompt: Prompt) -> Bool {
        guard rootID != nil else { return true }
        guard let folder = prompt.folderId, rootFolders.contains(folder) else { return false }
        guard let topic else { return true }
        if let ids = topic.folderIDs { return ids.contains(folder) }
        return prompt.tags.contains(topic.title)
    }

    var folderID: String? { topic?.folderIDs == nil ? rootID : topicID }

    var folderIDs: Set<String>? {
        guard rootID != nil else { return nil }
        return topic?.folderIDs ?? rootFolders
    }

    var topicTag: String? { topic?.folderIDs == nil ? topic?.title : nil }

    private func descendants(of id: String) -> Set<String> {
        var ids: Set = [id]
        var pending = [id]
        while let parent = pending.popLast() {
            for child in children[parent, default: []] where ids.insert(child.id).inserted {
                pending.append(child.id)
            }
        }
        return ids
    }
}

enum NotchMatches {
    // Run the expensive localized comparisons off the main actor. The model
    // validates the search generation again before publishing this order.
    nonisolated static func prepare(_ results: [SearchResult], for query: String) async -> [SearchResult] {
        prioritize(results, for: query, checkCancellation: true)
    }

    /// Keep the repository's pin/recency and search ranking inside each group.
    static func prioritize(
        _ results: [SearchResult], for query: String, checkCancellation: Bool = false
    ) -> [SearchResult] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return results }
        var exact: [SearchResult] = []
        var titles: [SearchResult] = []
        var remaining: [SearchResult] = []
        for result in results {
            if checkCancellation && Task.isCancelled { return [] }
            let prompt = result.prompt
            if prompt.name.localizedCaseInsensitiveCompare(term) == .orderedSame
                || prompt.tags.first?.localizedCaseInsensitiveCompare(term) == .orderedSame {
                exact.append(result)
            } else if prompt.name.localizedCaseInsensitiveContains(term) {
                titles.append(result)
            } else {
                remaining.append(result)
            }
        }
        return exact + titles + remaining
    }
}
