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
