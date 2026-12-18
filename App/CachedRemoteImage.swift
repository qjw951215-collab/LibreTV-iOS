import SwiftUI
import UIKit
import ImageIO

@MainActor private final class PosterCache {
    static let shared=PosterCache()
    private let cache=NSCache<NSURL,UIImage>()
    private var pending:[URL:Task<UIImage?,Never>]=[:]
    private static let anonymousSession: URLSession = {
        let config=URLSessionConfiguration.default
        // Honor origin cache directives and keep poster bytes in a bounded disk cache.
        // This session must never carry the LibreTV login cookies or credentials.
        config.urlCache=URLCache(memoryCapacity:8*1024*1024,diskCapacity:96*1024*1024,diskPath:"LibreTV-Posters")
        config.requestCachePolicy = .useProtocolCachePolicy
        config.httpShouldSetCookies=false
        config.httpCookieStorage=nil
        config.urlCredentialStorage=nil
        config.timeoutIntervalForRequest=7
        config.timeoutIntervalForResource=9
        return URLSession(configuration:config)
    }()
    init() {
        cache.totalCostLimit=48*1024*1024
        cache.countLimit=120
    }
    func load(_ url:URL) async -> UIImage? {
        if let image=cache.object(forKey:url as NSURL) { return image }
        if let task=pending[url] { return await task.value }
        let task=Task<UIImage?,Never> {
            if url.path.hasSuffix("/api/proxy"),
               let raw=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name=="url"})?.value,
               let direct=URL(string:raw),direct.scheme?.lowercased()=="https",direct.host != nil,direct.user==nil,direct.password==nil {
                if let image=await Self.fetch(direct,session:Self.anonymousSession,timeout:7) { return image }
            }
            return await Self.fetch(url,session:URLSession.shared,timeout:18)
        }
        pending[url]=task
        let image=await task.value
        pending[url]=nil
        if let image=image, let cg=image.cgImage { cache.setObject(image,forKey:url as NSURL,cost:cg.width*cg.height*4) }
        return image
    }
    private static func fetch(_ url:URL,session:URLSession,timeout:TimeInterval) async -> UIImage? {
        var req=URLRequest(url:url)
        req.cachePolicy = .useProtocolCachePolicy
        req.timeoutInterval=timeout
        guard let (data,response)=try? await session.data(for:req),
              let status=response as? HTTPURLResponse,(200..<300).contains(status.statusCode),
              data.count<=20*1024*1024 else { return nil }
        return await Task.detached(priority:.utility) {
            guard let source=CGImageSourceCreateWithData(data as CFData,nil) else { return nil as UIImage? }
            let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:960,kCGImageSourceCreateThumbnailWithTransform:true]
            guard let cg=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { return nil }
            return UIImage(cgImage:cg)
        }.value
    }
}
struct CachedRemoteImage<Content:View>: View {
    let url:URL?
    @ViewBuilder let content:(AsyncImagePhase)->Content
    @State private var phase:AsyncImagePhase = .empty
    var body:some View {
        content(phase).task(id:url) {
            phase = .empty
            guard let target=url else { phase = .failure(URLError(.badURL)); return }
            let result=await PosterCache.shared.load(target)
            guard !Task.isCancelled else { return }
            if let image=result { phase = .success(Image(uiImage:image)) }
            else { phase = .failure(URLError(.cannotDecodeContentData)) }
        }
    }
}
