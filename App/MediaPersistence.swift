import Foundation

// Local, backwards-compatible metadata store. No passwords or media files are stored here.
struct MediaPersistence {
    private let defaults=UserDefaults.standard
    func save<T:Encodable>(_ value:T,key:String) {
        if let data=try? JSONEncoder().encode(value) { defaults.set(data,forKey:key) }
    }
    func read<T:Decodable>(_ type:T.Type,key:String)->T? {
        guard let data=defaults.data(forKey:key) else { return nil }
        return try? JSONDecoder().decode(type,from:data)
    }
}
