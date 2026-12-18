import Foundation
struct VODSource: Codable, Identifiable, Hashable {
    var key: String?
    var name: String
    var url: String
    var detail: String?
    var isAdult: Bool?
    var enabled: Bool?
    var id: String { url }
    var active: Bool { enabled != false && isAdult != true }
    func normalized() -> VODSource {
        var s = self
        s.key = key ?? UUID().uuidString
        while s.url.hasSuffix("/") { s.url.removeLast() }
        return s
    }
}
struct Movie: Codable, Identifiable, Hashable {
    let sourceKey: String
    let sourceName: String
    let vodId: String
    let name: String
    let pic: String?
    let typeName: String?
    let year: String?
    let area: String?
    let remarks: String?
    let sourceUrl: String?
    let isAdult: Bool?
    var score: String? = nil
    var id: String { sourceKey + "_" + vodId }
}
struct FilmInfo: Codable {
    let title: String?
    let cover: String?
    let desc: String?
    let typeName: String?
    let year: String?
    let area: String?
    let director: String?
    let actor: String?
    let remarks: String?
    let sourceKey: String
    let sourceName: String
    let sourceUrl: String?
}
struct FilmDetail: Codable { let episodes: [String]; let videoInfo: FilmInfo }
struct SearchFailure: Codable { let sourceKey: String; let error: String }
struct SearchReply: Codable { let list: [Movie]; let failures: [SearchFailure] }
struct SearchStreamReply: Decodable { let type:String; let list:[Movie]?; let failures:[SearchFailure]?; let ok:Bool? }
struct Trending: Codable, Identifiable { let id: String; let title: String; let cover: String; let rating: String? }
struct TrendingReply: Codable { let items: [Trending] }
struct StatusReply: Codable { let passwordRequired: Bool; let verified: Bool; let version: String; let defaultSources: [VODSource]? }
struct AuthReply: Codable { let success: Bool? }
struct ErrorReply: Codable { let error: String? }
struct SubscriptionReply: Codable { let name: String?; let sources: [VODSource] }
struct ImportedSources: Codable { let customAPIs: [VODSource]?; let selectedKeys: [String]? }
struct LegacyEnvelope: Codable { let state: ImportedSources? }
struct SearchBody: Encodable { let wd: String; let sources: [VODSource]; let filterAdult = true }
struct PasswordBody: Codable { let password: String }
struct WatchRecord: Codable, Identifiable {
    let movie: Movie
    let episode: Int
    var position: Double? = nil
    var duration: Double? = nil
    var id: String { movie.id }
    var resumeTime: Double {
        guard let p=position, p.isFinite, p>=0 else { return 0 }
        if let d=duration,d.isFinite,d>0,p>=d-5 { return 0 }
        return p
    }
    var progress: Double {
        guard let p=position,let d=duration,p.isFinite,d.isFinite,d>0 else { return 0 }
        return min(1,max(0,p/d))
    }
}
enum HotCategory: String, CaseIterable, Identifiable {
    case movie = "douban_movie_weekly", domestic = "douban_tv_chinese", international = "douban_tv_global", variety = "douban_show_chinese", overseasVariety = "douban_show_global", baidu = "baidu_teleplay"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .movie: return "电影"; case .domestic: return "国产剧"; case .international: return "海外剧"; case .variety: return "综艺"; case .overseasVariety: return "海外综艺"; case .baidu: return "热播剧"
        }
    }
}
