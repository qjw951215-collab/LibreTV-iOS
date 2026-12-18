import SwiftUI
import UIKit
import ImageIO

@MainActor private final class PosterCache {
    static let shared=PosterCache()
    private let cache=NSCache<NSURL,UIImage>()
    private var pending:[URL:Task<UIImage?,Never>]=[:]
    init() {
        cache.totalCostLimit=48*1024*1024
        cache.countLimit=120
    }
    func load(_ url:URL) async -> UIImage? {
        if let image=cache.object(forKey:url as NSURL) { return image }
        if let task=pending[url] { return await task.value }
        let task=Task<UIImage?,Never> {
            var req=URLRequest(url:url)
            req.cachePolicy = .returnCacheDataElseLoad
            req.timeoutInterval=18
            guard let (data,response)=try? await URLSession.shared.data(for:req),
                  let status=response as? HTTPURLResponse, (200..<300).contains(status.statusCode),
                  let source=CGImageSourceCreateWithData(data as CFData,nil) else { return nil }
            let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:960,kCGImageSourceCreateThumbnailWithTransform:true]
            guard let cg=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { return nil }
            return UIImage(cgImage:cg)
        }
        pending[url]=task
        let image=await task.value
        pending[url]=nil
        if let image=image, let cg=image.cgImage { cache.setObject(image,forKey:url as NSURL,cost:cg.width*cg.height*4) }
        return image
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
