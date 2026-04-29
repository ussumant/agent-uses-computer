import Foundation

public struct HNHeadline: Equatable {
    public let id: Int
    public let title: String
    public let url: URL

    public init(id: Int, title: String, url: URL) {
        self.id = id
        self.title = title
        self.url = url
    }
}

public protocol HackerNewsClient {
    func topHeadlines(limit: Int) async throws -> [HNHeadline]
}

public struct LiveHackerNewsClient: HackerNewsClient {
    public init() {}

    public func topHeadlines(limit: Int) async throws -> [HNHeadline] {
        let topURL = URL(string: "https://hacker-news.firebaseio.com/v0/topstories.json")!
        let (topData, _) = try await URLSession.shared.data(from: topURL)
        let ids = try JSONDecoder().decode([Int].self, from: topData)

        var headlines: [HNHeadline] = []
        for id in ids.prefix(limit) {
            let itemURL = URL(string: "https://hacker-news.firebaseio.com/v0/item/\(id).json")!
            let (itemData, _) = try await URLSession.shared.data(from: itemURL)
            let item = try JSONDecoder().decode(HNItem.self, from: itemData)
            guard let title = item.title, !title.isEmpty else { continue }
            let link = item.url.flatMap(URL.init(string:)) ?? URL(string: "https://news.ycombinator.com/item?id=\(id)")!
            headlines.append(HNHeadline(id: id, title: title, url: link))

            if headlines.count == limit {
                break
            }
        }

        guard headlines.count == limit else {
            throw AgentError.executionFailed("Hacker News returned \(headlines.count) headlines, expected \(limit).")
        }

        return headlines
    }

    private struct HNItem: Decodable {
        let title: String?
        let url: String?
    }
}
