import Foundation

/// Rejects duplicated and stale packets per peer session (64-packet sliding bitmap, tolerates UDP reordering).
///
/// Feed it only packets that already passed AEAD authentication, so forged traffic can never change its state.
/// A peer relaunch shows up as a new sessionID: quiet sessions are then retired and their packets refused for
/// good. A session heard in the last `staleAfter` seconds is never evicted, so replaying an old capture
/// cannot knock the live peer off.
///
/// ponytail: without a handshake, a session captured before *this* app launched can be replayed once;
/// closing that needs a challenge-response exchange, add it if the LAN threat model ever calls for it.
public struct ReplayWindow: Sendable {
    public static let windowSize: UInt64 = 64
    static let maxActiveSessions = 4
    static let maxRetired = 64
    static let staleAfter: TimeInterval = 2

    private struct Session: Sendable {
        var highest: UInt64
        var seen: UInt64 // bit i = packet (highest - i) already accepted
        var lastSeen: TimeInterval
    }

    private var sessions: [UInt32: Session] = [:]
    private var retired: [UInt32] = []

    public init() {}

    /// - Parameter now: monotonic seconds (e.g. `ProcessInfo.processInfo.systemUptime`).
    public mutating func accept(sessionID: UInt32, sequence: UInt64, now: TimeInterval) -> Bool {
        if var session = sessions[sessionID] {
            guard Self.mark(&session, sequence) else { return false }
            session.lastSeen = now
            sessions[sessionID] = session
            return true
        }
        guard !retired.contains(sessionID) else { return false }

        for (id, session) in sessions where now - session.lastSeen >= Self.staleAfter {
            retire(id)
        }
        guard sessions.count < Self.maxActiveSessions else { return false }
        sessions[sessionID] = Session(highest: sequence, seen: 1, lastSeen: now)
        return true
    }

    private static func mark(_ session: inout Session, _ sequence: UInt64) -> Bool {
        if sequence > session.highest {
            let shift = sequence - session.highest
            session.seen = shift >= windowSize ? 1 : (session.seen << shift) | 1
            session.highest = sequence
            return true
        }
        let offset = session.highest - sequence
        guard offset < windowSize else { return false }
        let bit: UInt64 = 1 << offset
        guard session.seen & bit == 0 else { return false }
        session.seen |= bit
        return true
    }

    private mutating func retire(_ id: UInt32) {
        sessions[id] = nil
        retired.append(id)
        if retired.count > Self.maxRetired { retired.removeFirst() }
    }
}
