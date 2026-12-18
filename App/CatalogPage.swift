import Foundation

enum CatalogError: Error { case invalid }

struct CatalogPage: Decodable {
    struct Row: Decodable {
        struct Key: CodingKey {
            let stringValue: String
            init(stringValue: String) { self.stringValue = stringValue }
            var intValue: Int? { nil }
            init?(intValue: Int) { return nil }
        }
        private var fields = [String:String]()
        init(from decoder: Decoder) throws {
            let data = try decoder.container(keyedBy:Key.self)
            for key in data.allKeys {
                let name = key.stringValue
                if let n = try? data.decode(Int.self,forKey:key) { fields[name] = String(n) }
                else if let s = try? data.decode(String.self,forKey:key) {
                    let value = s.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !value.isEmpty { fields[name] = value }
                } else if let rating = try? data.decode(Double.self,forKey:key) { fields[name] = String(rating) }
                else if let flag = try? data.decode(Bool.self,forKey:key) { fields[name] = String(flag) }
            }
        }
        subscript(_ name:String) -> String? { fields[name] }
    }
    enum Keys: String, CodingKey { case list, categories = "class" }
    let page, last: Int?
    let rows: [Row]
    let categories: [String:String]

    init(from decoder: Decoder) throws {
        let meta = try Row(from:decoder)
        let data = try decoder.container(keyedBy:Keys.self)
        if let code = meta["code"], !["1","200"].contains(code) { throw CatalogError.invalid }
        page = meta["page"].flatMap(Int.init)
        last = meta["pagecount"].flatMap(Int.init)
        rows = try data.decode([Row].self,forKey:.list)
        if !rows.isEmpty && !rows.contains(where:{ $0["vod_id"] != nil && $0["vod_name"] != nil }) {
            throw CatalogError.invalid
        }
        var names = [String:String]()
        for row in ((try? data.decode([Row].self,forKey:.categories)) ?? []) + rows {
            if let id = row["type_id"], let name = row["type_name"] { names[id] = name }
        }
        categories = names
    }

    static func allowed(_ name:String) -> Bool {
        let blocked = ["伦理","倫理","福利","擦边","里番","门事件","萝莉少女","制服诱惑","国产传媒","cosplay","黑丝诱惑","无码","有码","swag","网红主播","色情","同性片","91视频","自拍偷拍","mini传媒","成人","18+"]
        return !blocked.contains { name.localizedCaseInsensitiveContains($0) }
    }

    static func endpoint(_ source:VODSource, action:String, page:Int, category:String?) throws -> String {
        guard source.active, var url = URLComponents(string:source.url),
              ["http","https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              url.user == nil, url.password == nil else { throw CatalogError.invalid }
        var query = (url.queryItems ?? []).filter { !["wd","ids","ac","pg","t"].contains($0.name.lowercased()) }
        query.append(.init(name:"ac",value:action))
        query.append(.init(name:"pg",value:String(page)))
        if let category { query.append(.init(name:"t",value:category)) }
        url.fragment = nil
        url.queryItems = query
        guard let result = url.url?.absoluteString else { throw CatalogError.invalid }
        return result.replacingOccurrences(of:"+",with:"%2B")
    }
}

struct CatalogCursor: Codable {
    var next = 1
    var finished = false
    var categories = [String:String]()
    var seen = Set<String>()
    var action = "detail"

    mutating func consume(_ data:CatalogPage, source:VODSource, category:String?) throws -> [Movie] {
        guard source.active, data.page == nil || data.page == next else { throw CatalogError.invalid }
        categories.merge(data.categories) { _, new in new }
        let count = seen.count
        var movies = [Movie]()
        for row in data.rows {
            guard let id = row["vod_id"], let title = row["vod_name"],
                  seen.insert(id).inserted else { continue }
            let type = row["type_id"] ?? ""
            let name = categories[type] ?? ""
            guard category == nil || type.isEmpty || type == category,
                  CatalogPage.allowed(name), CatalogPage.allowed(row["type_name"] ?? ""),
                  !["1","true"].contains(row["isAdult"] ?? "") else { continue }
            let score = row["vod_douban_score"] ?? row["vod_score"]
            movies.append(Movie(sourceKey:source.url,sourceName:source.name,vodId:id,
                                name:title,pic:row["vod_pic"],typeName:row["type_name"] ?? name,
                                year:row["vod_year"],area:row["vod_area"],remarks:row["vod_remarks"],
                                sourceUrl:source.url,isAdult:false,score:(Double(score ?? "") ?? 0) > 0 ? score : nil))
        }
        finished = seen.count == count || next >= (data.last ?? Int.max)
        next += 1
        return movies
    }
}

