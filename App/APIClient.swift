import Foundation

enum ClientError: LocalizedError {
    case message(String)
    case unauthorized
    var errorDescription: String? {
        switch self { case .message(let text): return text; case .unauthorized: return "请先登录服务器" }
    }
}
struct APIClient {
    let server: URL
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 60
        config.httpCookieStorage = .shared
        config.httpShouldSetCookies = true
        return URLSession(configuration: config)
    }()
    func url(_ path: String, query: [URLQueryItem] = []) -> URL? {
        let endpoint = server.appendingPathComponent("api").appendingPathComponent(path)
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        if !query.isEmpty { components?.queryItems = query }
        return components?.url
    }
    func request<T: Decodable>(_ type: T.Type, _ path: String, method: String = "GET",
                               query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        guard let url = url(path, query: query) else { throw ClientError.message("服务器地址无效") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Self.session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw ClientError.message("无效的服务器响应") }
        if !(200..<300).contains(http.statusCode) {
            let message = (try? JSONDecoder().decode(ErrorReply.self, from: data))?.error
            if http.statusCode == 401 && path != "auth" { throw ClientError.unauthorized }
            throw ClientError.message(message ?? "服务器返回 HTTP \(http.statusCode)")
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw ClientError.message("服务器响应格式异常，请稍后重试") }
    }
    @MainActor
    func streamSearch(_ body:Data,onEvent:@MainActor (SearchStreamReply)->Void) async throws {
        guard let url=url("search",query:[.init(name:"stream",value:"1")]) else { throw ClientError.message("服务器地址无效") }
        var req=URLRequest(url:url)
        req.httpMethod="POST"
        req.httpBody=body
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.setValue("application/x-ndjson, application/json",forHTTPHeaderField:"Accept")
        let (bytes,response)=try await Self.session.bytes(for:req)
        guard let http=response as? HTTPURLResponse else { throw ClientError.message("服务器响应无效") }
        if http.statusCode==401 { throw ClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else { throw ClientError.message("搜索服务暂不可用") }
        var gotFinal=false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard !line.isEmpty,let data=line.data(using:.utf8) else { continue }
            if let value=try? JSONDecoder().decode(SearchStreamReply.self,from:data) {
                onEvent(value); if value.type=="done" { gotFinal=true;break }
            } else if let value=try? JSONDecoder().decode(SearchReply.self,from:data) {
                onEvent(SearchStreamReply(type:"done",list:value.list,failures:value.failures,ok:nil));gotFinal=true;break
            }
        }
        if !gotFinal { throw ClientError.message("搜索连接中断，请稍后重试") }
    }
    func imageURL(_ text: String?) -> URL? {
        guard let text = text, !text.isEmpty, let link = URL(string:text),
              let scheme = link.scheme?.lowercased(), ["http","https"].contains(scheme) else { return nil }
        return url("proxy", query: [.init(name:"url", value:text)])
    }
    func playURL(_ text: String, proxy: Bool) -> URL? {
        guard let link = URL(string:text), let scheme = link.scheme?.lowercased(), ["http","https"].contains(scheme) else { return nil }
        return proxy || scheme == "http" ? url("proxy", query:[.init(name:"url",value:text)]) : link
    }
}
