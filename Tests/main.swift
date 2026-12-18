import Foundation

let accepted = ["https://example.com", "https://example.com/libretv/", "https://example.com:8443"]
let rejected = ["", "example.com", "http://example.com", "https://", "https://user:password@example.com", "https://example.com?q=secret", "https://example.com/#secret", "https://example.com:65536", "https://example.com/a b", "file:///tmp/test"]
for text in accepted { precondition(ServerAddress.parse(text) != nil, "Expected valid: \(text)") }
for text in rejected { precondition(ServerAddress.parse(text) == nil, "Expected invalid: \(text)") }
print("Server URL checks passed (\(accepted.count + rejected.count) cases)")

let sourceJSON = #"{"name":"Example","url":"https://example.com/api.php/provide/vod","isAdult":false}"#
let imported = try JSONDecoder().decode(VODSource.self,from:Data(sourceJSON.utf8)).normalized()
precondition(imported.key != nil && imported.active)
let query = try JSONEncoder().encode(SearchBody(wd:"test",sources:[imported]))
let obj = try JSONSerialization.jsonObject(with:query) as! [String:Any]
precondition(obj["filterAdult"] as? Bool == true)
let searchJSON = #"{"list":[{"vodId":"42","name":"Film","sourceKey":"one","sourceName":"Example","sourceUrl":"https://example.com/api.php/provide/vod"}],"failures":[]}"#
let reply = try JSONDecoder().decode(SearchReply.self,from:Data(searchJSON.utf8))
precondition(reply.list.count == 1 && reply.list[0].id == "one_42")
let detailJSON = #"{"episodes":["https://example.com/media/index.m3u8"],"videoInfo":{"sourceKey":"one","sourceName":"Example","title":"Film"}}"#
let detail = try JSONDecoder().decode(FilmDetail.self,from:Data(detailJSON.utf8))
precondition(detail.episodes.count == 1)
print("Native API model checks passed")

let sampleEvent = #"{"type":"source","list":[{"vodId":"42","name":"Film","sourceKey":"one","sourceName":"Example"}],"ok":true}"#
let streamed = try JSONDecoder().decode(SearchStreamReply.self,from:Data(sampleEvent.utf8))
precondition(streamed.type == "source" && streamed.ok == true && streamed.list?.count == 1)
let doneEvent = #"{"type":"done","list":[],"failures":[{"sourceKey":"one","error":"timeout"}]}"#
let done = try JSONDecoder().decode(SearchStreamReply.self,from:Data(doneEvent.utf8))
precondition(done.type == "done" && done.failures?.count == 1)
print("Incremental search event checks passed")


let existingMovie=reply.list[0]
let oldData=try JSONSerialization.data(withJSONObject:["movie":try JSONSerialization.jsonObject(with:JSONEncoder().encode(existingMovie)),"episode":0])
let oldWatch=try JSONDecoder().decode(WatchRecord.self,from:oldData)
precondition(oldWatch.resumeTime==0 && oldWatch.progress==0)
let saved=WatchRecord(movie:existingMovie,episode:0,position:30,duration:100)
precondition(saved.resumeTime==30 && abs(saved.progress-0.3)<0.001)
let completed=WatchRecord(movie:existingMovie,episode:0,position:98,duration:100)
precondition(completed.resumeTime==0 && abs(completed.progress-0.98)<0.001)
let restored=try JSONDecoder().decode(WatchRecord.self,from:JSONEncoder().encode(saved))
precondition(restored.resumeTime==30 && restored.id==existingMovie.id)
print("Watch history compatibility and resume checks passed")

func catalogPage(_ json:String) throws -> CatalogPage {
    try JSONDecoder().decode(CatalogPage.self,from:Data(json.utf8))
}
let cms = VODSource(key:"a",name:"A",url:"https://example.org/vod?key=a%2Bb&pg=1&wd=test")
let endpoint = try CatalogPage.endpoint(cms,action:"videolist",page:3,category:"12")
precondition(endpoint == "https://example.org/vod?key=a%2Bb&ac=videolist&pg=3&t=12")
var disabled = cms
disabled.enabled = false
precondition((try? CatalogPage.endpoint(disabled,action:"detail",page:1,category:nil)) == nil)
let pageOne = try catalogPage(#"{"code":"1","page":"1","pagecount":2,"class":[{"type_id":"12","type_name":"动画"},{"type_id":9,"type_name":"福利"}],"list":[{"vod_id":1,"vod_name":"A","type_id":12,"vod_year":2025},{"vod_id":"1","vod_name":"A"},{"vod_id":2,"vod_name":"B","type_id":"9"},{"vod_id":3,"vod_name":"C","isAdult":true},{}]}"#)
var cursor = CatalogCursor()
let firstPage = try cursor.consume(pageOne,source:cms,category:nil)
precondition(firstPage.count == 1 && firstPage[0].year == "2025" && firstPage[0].typeName == "动画")
precondition(cursor.next == 2 && !cursor.finished)
precondition((try? cursor.consume(pageOne,source:cms,category:nil)) == nil)
let pageTwo = try catalogPage(#"{"page":2,"pagecount":"2","list":[{"vod_id":"1","vod_name":"A"},{"vod_id":"04","vod_name":"D"}]}"#)
let secondPage = try cursor.consume(pageTwo,source:cms,category:nil)
precondition(secondPage.map(\.vodId) == ["04"] && cursor.finished)
let unpaged = try catalogPage(#"{"list":[{"vod_id":"1","vod_name":"A","type_id":"12"},{"vod_id":2,"vod_name":"B","type_id":13}]}"#)
var otherCursor = CatalogCursor()
let filtered = try otherCursor.consume(unpaged,source:cms,category:"12")
precondition(filtered.map(\.id) == firstPage.map(\.id))
let repeated = try otherCursor.consume(unpaged,source:cms,category:"12")
precondition(repeated.isEmpty && otherCursor.finished)
precondition((try? catalogPage(#"{"code":0,"list":[]}"#)) == nil)
precondition((try? catalogPage(#"{"list":[{"invalid":true}]}"#)) == nil)
print("Catalog pagination, identity, filtering and request checks passed")

var inactiveCursor = CatalogCursor()
precondition((try? inactiveCursor.consume(pageOne,source:disabled,category:nil)) == nil)
disabled.enabled = true
disabled.isAdult = true
precondition((try? inactiveCursor.consume(pageOne,source:disabled,category:nil)) == nil)

let legacySource = VODSource(key:"original",name:"Old",url:"https://EXAMPLE.org:443/movie/")
let sameSource = VODSource(key:"updated",name:"New",url:"https://example.org/movie")
let feedURL = "https://example.org/list"
let payload = SubscriptionReply(name:"Films",sources:[sameSource,legacySource])
var migrated = SourceBook(oldSources:[legacySource],oldURLs:[feedURL])
let originalID = migrated.feeds[0].id
precondition(migrated.entries[0].legacy && migrated.entries[0].owners.isEmpty)
migrated.sync(originalID,payload)
precondition(migrated.sources.count == 1 && migrated.sources[0].key == "original")
precondition(migrated.entries[0].legacy && migrated.entries[0].owners == [originalID])
var keep = migrated
keep.delete(originalID,selecting:[])
precondition(keep.sources.count == 1 && keep.feeds.isEmpty)
migrated.delete(originalID,selecting:[sameSource.url])
precondition(migrated.sources.isEmpty)
var shared = SourceBook()
let a = shared.add(feedURL)!
let b = shared.add("https://example.org/list2")!
shared.sync(a,payload)
shared.sync(b,payload)
shared.feeds[0].enabled = false
precondition(shared.sources.count == 1 && shared.sources[0].active)
shared.feeds[1].enabled = false
precondition(!shared.sources[0].active)
shared.feeds[1].enabled = true
var manual = shared
manual.merge([sameSource],origin:.manual)
manual.delete(a,selecting:[sameSource.url])
manual.delete(b,selecting:[sameSource.url])
precondition(manual.sources.count == 1 && manual.sources[0].active)
var defaultsBook = shared
defaultsBook.merge([sameSource],origin:.server)
defaultsBook.delete(a,selecting:[sameSource.url])
defaultsBook.delete(b,selecting:[sameSource.url])
precondition(defaultsBook.sources.first?.active == true)
shared.delete(a,selecting:[sameSource.url])
precondition(shared.sources[0].active && shared.entries[0].owners == [b])
shared.entries[0].source.enabled = false
shared.sync(b,SubscriptionReply(name:nil,sources:[]))
precondition(shared.sources.isEmpty)
shared.sync(b,payload)
precondition(!shared.sources[0].active && shared.sources[0].key == "updated")
let owner = shared.feeds[0]
shared.remove([sameSource.url],from:owner)
shared.sync(b,payload)
precondition(shared.sources.isEmpty)
shared.delete(b,selecting:[])
let again = shared.add(owner.url)!
shared.sync(again,payload)
precondition(shared.sources.isEmpty)
let restoredBook = try JSONDecoder().decode(SourceBook.self,from:JSONEncoder().encode(shared))
precondition(restoredBook.feeds[0].id == again && restoredBook.sources.isEmpty)
var oldOffline = SourceBook(oldSources:[legacySource],oldURLs:[feedURL])
oldOffline.remove([sameSource.url],from:nil)
oldOffline.sync(oldOffline.feeds[0].id,payload)
precondition(oldOffline.sources.isEmpty)
print("Subscription migration, shared ownership, opt-outs, deletion and persistence passed")

let cacheDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("libretv-cache-tests-" + UUID().uuidString)
let diskCache = CatalogDiskCache(directory: cacheDirectory)
let cacheServer = URL(string: "https://server.example.org")!
let cacheKey = CatalogDiskCache.key(server: cacheServer, source: cms, category: nil, genre: nil)
precondition(cacheKey != CatalogDiskCache.key(server: cacheServer, source: cms, category: "12", genre: nil))
precondition(cacheKey != CatalogDiskCache.key(server: cacheServer, source: cms, category: nil, genre: "动画"))
precondition(cacheKey != CatalogDiskCache.key(server: URL(string: "https://other.example.org")!, source: cms, category: nil, genre: nil))
var cacheCursor = CatalogCursor()
let cacheMovies = try cacheCursor.consume(pageOne,source:cms,category:nil)
let snapshot = CatalogSnapshot(saved: Date(), movies: cacheMovies, cursor: cacheCursor)
await diskCache.write(snapshot, key: cacheKey)
// Reopen a separate cache instance to verify persistence rather than memory reuse.
let reopened = CatalogDiskCache(directory: cacheDirectory)
let diskSnapshot = await reopened.read(cacheKey)
precondition(diskSnapshot?.movies == cacheMovies && diskSnapshot?.cursor.next == 2 && diskSnapshot?.fresh == true)
let older = CatalogSnapshot(saved: snapshot.saved.addingTimeInterval(-20*60), movies: [], cursor: CatalogCursor())
await reopened.write(older, key: cacheKey)
let kept = await reopened.read(cacheKey)
precondition(kept?.movies == cacheMovies && kept?.saved == snapshot.saved)
var renamed = cms
renamed.name = "Different source name"
precondition(cacheKey != CatalogDiskCache.key(server: cacheServer, source: renamed, category: nil, genre: nil))
let isolated = await reopened.read(CatalogDiskCache.key(server: cacheServer, source: cms, category: "12", genre: nil))
precondition(isolated == nil)
var resumedCursor = diskSnapshot!.cursor
let resumedMovies = try resumedCursor.consume(pageTwo,source:cms,category:nil)
precondition(resumedMovies.map(\.vodId) == ["04"] && resumedCursor.finished)
let expired = await reopened.read(cacheKey, now: Date().addingTimeInterval(8*24*60*60))
precondition(expired == nil)
let afterExpiry = await reopened.read(cacheKey)
precondition(afterExpiry == nil)
await reopened.removeAll()
print("Catalogue disk cache key isolation, persistence, pagination and expiry passed")
