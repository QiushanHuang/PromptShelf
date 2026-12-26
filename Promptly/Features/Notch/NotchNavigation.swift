import Foundation

/// These names identify the two Starter libraries. Only the display values
/// follow the interface language. Filters always use the source folder or tag.
private struct NotchName {
    let chinese: String
    let english: String
    let shortChinese: String
    let shortEnglish: String

    init(_ chinese: String, _ english: String, _ shortChinese: String, _ shortEnglish: String) {
        self.chinese = chinese
        self.english = english
        self.shortChinese = shortChinese
        self.shortEnglish = shortEnglish
    }

    var title: String { L10n.text(chinese, english) }
    var shortTitle: String { L10n.text(shortChinese, shortEnglish) }
    func matches(_ name: String) -> Bool { name == chinese || name == english }

    static let common = Self("常用指令", "Common Commands", "常用指令", "Common")
    static let workflow = Self("项目工作流", "Project Workflows", "项目工作流", "Workflows")
    static let roots = [common, workflow]
    static let categories = [
        Self("目标与规划", "Goals & Planning", "规划", "Plan"),
        Self("判断与决策", "Decisions", "判断", "Decide"),
        Self("方法与协作", "Methods & Collaboration", "协作", "Methods"),
        Self("推进与复盘", "Progress & Review", "推进", "Progress"),
        Self("科研验证", "Research", "科研", "Research"),
        Self("表达与交付", "Writing & Delivery", "表达", "Writing")
    ]
    static let stages = [
        Self("启动与澄清", "Kickoff", "启动", "Kickoff"),
        Self("接手与协作", "Handoff", "接手", "Handoff"),
        Self("科研与判别", "Research & Testing", "科研", "Research"),
        Self("设计与开发", "Design & Development", "开发", "Design"),
        Self("验收与交付", "Acceptance & Delivery", "验收", "Delivery"),
        Self("复盘与成本", "Retrospective", "复盘", "Review")
    ]
}

/// Folder topics follow database IDs. Workflow topics use the source library's
/// tags so importing recipes does not add another level to the folder tree.
struct NotchTopic: Identifiable {
    let id: String
    let title: String
    let folderIDs: Set<String>?
    fileprivate var name: NotchName?

    var displayTitle: String { name?.title ?? title }
    var shortTitle: String {
        if let name { return name.shortTitle }
        if title == "作业帮", !L10n.isEnglish { return "作业" }
        return title
    }
}

struct NotchNavigation {
    private var availableRoots: [Folder] = []
    private var children: [String?: [Folder]] = [:]
    private var rootFolders = Set<String>()
    private(set) var topics: [NotchTopic] = []
    private(set) var rootID: String?
    private(set) var topicID: String?
    private var topic: NotchTopic?

    init(folders: [Folder]) {
        refresh(folders: folders)
        selectRoot(roots.first { NotchName.common.matches($0.name) }?.id)
    }

    // Keep two shortcuts when both libraries are installed. An active filter
    // stays attached to its original folder until the user changes it.
    var roots: [Folder] {
        NotchName.roots.compactMap { name in
            let matches = availableRoots.filter { name.matches($0.name) }
            return matches.first { $0.id == rootID } ?? matches.first { $0.name == name.title } ?? matches.first
        }
    }

    static func shortTitle(for folder: Folder) -> String {
        NotchName.roots.first { $0.matches(folder.name) }?.shortTitle ?? folder.name
    }

    static func displayTitle(for folder: Folder) -> String {
        NotchName.roots.first { $0.matches(folder.name) }?.title ?? folder.name
    }

    mutating func refresh(folders: [Folder]) {
        let selectedTopic = topicID
        children = Dictionary(grouping: folders, by: \.parentId)
        let top = children[nil, default: []]
        availableRoots = NotchName.roots.flatMap { root in
            [root.chinese, root.english].compactMap { name in top.first { $0.name == name } }
        }
        selectRoot(rootID)
        selectTopic(selectedTopic)
    }

    mutating func selectRoot(_ id: String?) {
        let root = availableRoots.first { $0.id == id }
        rootID = root?.id
        rootFolders.removeAll()
        topics.removeAll()
        selectTopic(nil)
        guard let root else { return }
        rootFolders = descendants(of: root.id)
        let isWorkflow = NotchName.workflow.matches(root.name)
        if isWorkflow {
            topics = NotchName.stages.map { stage in
                let tag = root.name == NotchName.workflow.english ? stage.english : stage.chinese
                return NotchTopic(id: "tag:" + tag, title: tag, folderIDs: nil, name: stage)
            }
        }
        for child in children[root.id, default: []] {
            let name = isWorkflow ? nil : NotchName.categories.first { category in
                let source = root.name == NotchName.common.english ? category.english : category.chinese
                return source == child.name
            }
            topics.append(NotchTopic(id: child.id, title: child.name, folderIDs: descendants(of: child.id), name: name))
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
