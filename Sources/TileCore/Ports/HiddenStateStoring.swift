@MainActor public protocol HiddenStateStoring: AnyObject {
    func load() -> [HiddenWindowRecord]
    func save(_ records: [HiddenWindowRecord])
    func clear()
}
