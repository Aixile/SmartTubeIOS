import Foundation

extension InnerTubeAPI: CommentsFetching {
    public func fetchComments(videoId: String) async throws -> [Comment] {
        try await fetchCommentsPage(videoId: videoId, sort: .top).comments
    }

    public func fetchCommentsPage(videoId: String, sort: CommentSort = .top) async throws -> CommentsPage {
        var body = makeBody(client: webClientContext)
        body["videoId"] = videoId
        let data = try await post(endpoint: "next", body: body)
        guard let panels = data["engagementPanels"] as? [[String: Any]] else { return CommentsPage() }
        var token: String?
        var panelSortTokens: [CommentSort: String] = [:]
        for panel in panels {
            guard let renderer = panel["engagementPanelSectionListRenderer"] as? [String: Any],
                (renderer["panelIdentifier"] as? String ?? "").lowercased().contains("comment")
            else { continue }
            let header = (renderer["header"] as? [String: Any])?["engagementPanelTitleHeaderRenderer"] as? [String: Any]
            let menu = (header?["menu"] as? [String: Any])?["sortFilterSubMenuRenderer"] as? [String: Any]
            panelSortTokens = parseCommentSortMenu(menu).tokens
            token = panelSortTokens[sort] ?? commentsToken(in: renderer["content"] as Any)
            if token != nil { break }
        }
        guard let token else { return CommentsPage() }
        let initial = try await fetchCommentsContinuation(token: token)
        // Engagement-panel responses omit the sort menu: it belongs to the watch-page header.
        if panelSortTokens[sort] == token {
            return CommentsPage(
                comments: initial.comments, continuation: initial.continuation,
                sortTokens: panelSortTokens, selectedSort: sort)
        }
        if initial.selectedSort == sort || (sort == .top && initial.selectedSort == nil) { return initial }
        guard let sortedToken = initial.sortTokens[sort] else {
            throw APIError.unavailable("This video's comments do not offer that sort order.")
        }
        return try await fetchCommentsContinuation(token: sortedToken)
    }

    /// The same /next endpoint supplies later comment pages and each level of replies.
    public func fetchCommentsContinuation(token: String) async throws -> CommentsPage {
        let data = try await post(endpoint: "next", body: makeBody(client: webClientContext, continuationToken: token))
        if data["error"] != nil { throw APIError.unavailable("Comments could not be loaded.") }
        return parseCommentsPage(from: data)
    }

    func parseCommentsPage(from json: [String: Any]) -> CommentsPage {
        let mutations =
            ((json["frameworkUpdates"] as? [String: Any])?["entityBatchUpdate"] as? [String: Any])?["mutations"]
            as? [[String: Any]] ?? []
        var entities: [String: [String: Any]] = [:]
        for mutation in mutations {
            guard let payload = mutation["payload"] as? [String: Any] else { continue }
            for value in payload.values {
                guard let entity = value as? [String: Any] else { continue }
                if let key = entity["key"] as? String ?? mutation["entityKey"] as? String { entities[key] = entity }
                if let id = (entity["properties"] as? [String: Any])?["commentId"] as? String { entities[id] = entity }
            }
        }
        var items: [[String: Any]] = []
        for key in ["onResponseReceivedEndpoints", "onResponseReceivedActions", "onResponseReceivedCommands"] {
            for action in json[key] as? [[String: Any]] ?? [] {
                for command in ["appendContinuationItemsAction", "reloadContinuationItemsCommand"] {
                    items += (action[command] as? [String: Any])?["continuationItems"] as? [[String: Any]] ?? []
                }
            }
        }
        if items.isEmpty, let continuations = json["continuationContents"] as? [String: Any] {
            for key in ["itemSectionContinuation", "commentRepliesContinuation"] {
                if let section = continuations[key] as? [String: Any] {
                    items += section["contents"] as? [[String: Any]] ?? []
                    if let token = commentsToken(in: section["continuations"] as Any) {
                        items.append([
                            "continuationItemRenderer": [
                                "continuationEndpoint": ["continuationCommand": ["token": token]]
                            ]
                        ])
                    }
                }
            }
        }
        var tokens: [CommentSort: String] = [:]
        var selected: CommentSort?
        for item in items {
            guard let header = item["commentsHeaderRenderer"] as? [String: Any],
                let menu = header["sortMenu"] as? [String: Any],
                let submenu = menu["sortFilterSubMenuRenderer"] as? [String: Any],
                let choices = submenu["subMenuItems"] as? [[String: Any]]
            else { continue }
            let metadata = parseCommentSortMenu(["subMenuItems": choices])
            tokens.merge(metadata.tokens) { _, new in new }
            selected = metadata.selected ?? selected
        }
        let list = parseCommentItems(items, entities: entities, depth: 0)
        return CommentsPage(
            comments: list.comments, continuation: list.token, sortTokens: tokens, selectedSort: selected)
    }

    private func parseCommentSortMenu(_ menu: [String: Any]?) -> (tokens: [CommentSort: String], selected: CommentSort?)
    {
        var tokens: [CommentSort: String] = [:]
        var selected: CommentSort?
        let choices = menu?["subMenuItems"] as? [[String: Any]] ?? []
        for (index, choice) in choices.prefix(CommentSort.allCases.count).enumerated() {
            let sort = CommentSort.allCases[index]
            tokens[sort] = commentsToken(
                in: choice["serviceEndpoint"] ?? choice["navigationEndpoint"] ?? choice["continuation"] as Any)
            if choice["selected"] as? Bool == true { selected = sort }
        }
        return (tokens, selected)
    }

    private func parseCommentItems(
        _ items: [[String: Any]], entities: [String: [String: Any]], depth: Int
    ) -> (comments: [Comment], token: String?) {
        guard depth < 30 else { return ([], nil) }
        var result: [Comment] = []
        var seen: Set<String> = []
        var next: String?
        for item in items {
            if let continuation = item["continuationItemRenderer"] ?? item["continuationItemViewModel"] {
                next = commentsToken(in: continuation)
                continue
            }
            let thread = item["commentThreadRenderer"] as? [String: Any]
            let source =
                thread?["commentViewModel"] as? [String: Any]
                ?? thread?["comment"] as? [String: Any] ?? item
            let reference = source["commentViewModel"] as? [String: Any] ?? source
            let legacy = source["commentRenderer"] as? [String: Any]
            let id = legacy?["commentId"] as? String ?? reference["commentId"] as? String
            guard let id, !id.isEmpty, seen.insert(id).inserted else { continue }
            let entity = (reference["commentKey"] as? String).flatMap { entities[$0] } ?? entities[id] ?? [:]
            let properties = entity["properties"] as? [String: Any] ?? [:]
            let author = entity["author"] as? [String: Any] ?? [:]
            let toolbar = entity["toolbar"] as? [String: Any] ?? properties["toolbarState"] as? [String: Any] ?? [:]
            let state = (reference["toolbarStateKey"] as? String).flatMap { entities[$0] } ?? toolbar
            let replies = (thread?["replies"] as? [String: Any])?["commentRepliesRenderer"] as? [String: Any] ?? [:]
            let childItems = replies["subThreads"] as? [[String: Any]] ?? replies["contents"] as? [[String: Any]] ?? []
            let children = parseCommentItems(childItems, entities: entities, depth: depth + 1)
            let replyToken =
                children.token ?? commentsToken(in: replies["viewReplies"] as Any)
                ?? commentsToken(in: replies["viewRepliesButton"] as Any)
                ?? commentsToken(in: legacy?["detailViewEndpoint"] as Any)
            let avatar =
                (author["avatarThumbnailUrl"] as? String)
                ?? (((legacy?["authorThumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]])?.last?["url"]
                    as? String)
            let count =
                toolbar["replyCount"] as? String ?? (legacy?["replyCount"] as? Int).map(String.init)
                ?? (legacy?["repliesCount"] as? [String: Any]).flatMap(extractText)
            result.append(
                Comment(
                    id: id,
                    author: author["displayName"] as? String ?? (legacy?["authorText"] as? [String: Any]).flatMap(
                        extractText) ?? "",
                    authorAvatarURL: avatar.flatMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) },
                    text: (properties["content"] as? [String: Any])?["content"] as? String
                        ?? (legacy?["contentText"] as? [String: Any]).flatMap(extractText) ?? "",
                    likeCount: toolbar["likeCountNotliked"] as? String ?? (legacy?["voteCount"] as? [String: Any])
                        .flatMap(extractText) ?? "",
                    publishedTime: properties["publishedTime"] as? String
                        ?? (legacy?["publishedTimeText"] as? [String: Any]).flatMap(extractText) ?? "",
                    isLiked: legacy?["isLiked"] as? Bool
                        ?? ["TOOLBAR_LIKE_STATE_LIKED", "LIKE_STATE_LIKED"].contains(
                            state["likeState"] as? String ?? ""),
                    replyCount: count, replies: children.comments, repliesContinuation: replyToken))
        }
        return (result, next)
    }

    /// Search only within the relevant endpoint, never across sibling threads.
    private func commentsToken(in value: Any, depth: Int = 0) -> String? {
        guard depth < 40 else { return nil }
        if let dict = value as? [String: Any] {
            if let command = dict["continuationCommand"] as? [String: Any], let token = command["token"] as? String {
                return token
            }
            for key in ["nextContinuationData", "reloadContinuationData"] {
                if let token = (dict[key] as? [String: Any])?["continuation"] as? String { return token }
            }
            // A continuation's button can carry a different command from its wrapper.
            if let button = dict["button"], let token = commentsToken(in: button, depth: depth + 1) { return token }
            for key in dict.keys.sorted() {
                if let token = commentsToken(in: dict[key] as Any, depth: depth + 1) { return token }
            }
        } else if let array = value as? [Any] {
            for item in array { if let token = commentsToken(in: item, depth: depth + 1) { return token } }
        }
        return nil
    }
}
