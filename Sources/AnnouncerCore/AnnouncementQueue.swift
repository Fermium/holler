import Foundation

/// One message at a time, in the order they came. Pure state: the app drives it.
public struct AnnouncementQueue: Sendable {
    public static let maxWaiting = 50
    public static let recentLimit = 20

    public enum ClosedBy: String, Sendable {
        /// Its time ran out.
        case finished
        /// Someone clicked it.
        case clicked
        /// An agent dismissed it.
        case dismissed
        /// The queue was cleared before or while it showed.
        case cleared
    }

    public struct Closed: Sendable, Equatable {
        public var announcement: Announcement
        public var closedBy: ClosedBy
        public var closedAt: Date
    }

    public private(set) var current: Announcement?
    public private(set) var currentStartedAt: Date?
    public private(set) var waiting: [Announcement] = []
    public private(set) var recent: [Closed] = []
    private var nextID = 1

    public init() {}

    public var isIdle: Bool { current == nil && waiting.isEmpty }

    /// Adds a message with a new id, like a3. Returns it and its place: 0 shows next or now.
    public mutating func enqueue(_ a: Announcement, now: Date = Date()) throws(AnnounceError) -> (Announcement, position: Int) {
        guard waiting.count < Self.maxWaiting else {
            throw AnnounceError(429, "queue_full", "\(Self.maxWaiting) messages are already waiting; try again later or clear the queue")
        }
        var item = a
        item.id = "a\(nextID)"
        item.createdAt = now
        nextID += 1
        waiting.append(item)
        return (item, waiting.count - (current == nil ? 1 : 0))
    }

    /// Starts the next message when nothing is showing.
    public mutating func startNext(now: Date = Date()) -> Announcement? {
        guard current == nil, !waiting.isEmpty else { return nil }
        current = waiting.removeFirst()
        currentStartedAt = now
        return current
    }

    /// Closes the message showing. Returns it, or nil when nothing showed or the id is stale.
    @discardableResult
    public mutating func finishCurrent(_ how: ClosedBy, id: String? = nil, now: Date = Date()) -> Announcement? {
        guard let c = current, id == nil || id == c.id else { return nil }
        current = nil
        currentStartedAt = nil
        remember(c, how, now)
        return c
    }

    /// Drops every waiting message and closes the one showing. Returns what went, showing first.
    @discardableResult
    public mutating func clear(now: Date = Date()) -> [Announcement] {
        var gone: [Announcement] = []
        if let c = finishCurrent(.cleared, now: now) { gone.append(c) }
        for w in waiting { remember(w, .cleared, now) }
        gone += waiting
        waiting = []
        return gone
    }

    /// Removes one waiting message, or closes it if it's showing.
    public mutating func remove(_ id: String, now: Date = Date()) -> Announcement? {
        if current?.id == id { return finishCurrent(.dismissed, now: now) }
        guard let i = waiting.firstIndex(where: { $0.id == id }) else { return nil }
        let a = waiting.remove(at: i)
        remember(a, .dismissed, now)
        return a
    }

    public func find(_ id: String) -> (Announcement, state: String)? {
        if let c = current, c.id == id { return (c, "showing") }
        if let w = waiting.first(where: { $0.id == id }) { return (w, "waiting") }
        if let r = recent.first(where: { $0.announcement.id == id }) { return (r.announcement, r.closedBy.rawValue) }
        return nil
    }

    private mutating func remember(_ a: Announcement, _ how: ClosedBy, _ now: Date) {
        recent.insert(Closed(announcement: a, closedBy: how, closedAt: now), at: 0)
        if recent.count > Self.recentLimit { recent.removeLast(recent.count - Self.recentLimit) }
    }
}
