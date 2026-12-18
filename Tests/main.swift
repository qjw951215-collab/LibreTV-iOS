import Foundation

let accepted = ["https://example.com", "https://example.com/libretv/", "https://example.com:8443"]
let rejected = ["", "example.com", "http://example.com", "https://", "https://user:password@example.com", "https://example.com?q=secret", "https://example.com/#secret", "https://example.com:65536", "https://example.com/a b", "file:///tmp/test"]
for text in accepted { precondition(ServerAddress.parse(text) != nil, "Expected valid: \(text)") }
for text in rejected { precondition(ServerAddress.parse(text) == nil, "Expected invalid: \(text)") }
print("Server URL checks passed (\(accepted.count + rejected.count) cases)")
