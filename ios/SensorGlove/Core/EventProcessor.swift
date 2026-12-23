import Foundation

/// Dedupe and replay bookkeeping (INTERFACES §3.4 rule 1). Pure value type: time is injected.
struct EventProcessor {
    static let ringSize: UInt32 = 20
    static let replayInterval: TimeInterval = 5

    private(set) var bootId: UInt16?
    private(set) var highestContiguous: UInt32
    private(set) var seenAbove: Set<UInt32> = []
    private var lastGapReplay: Date?

    init(bootId: UInt16?, highestContiguous: UInt32) {
        self.bootId = bootId
        self.highestContiguous = bootId == nil ? 0 : highestContiguous
    }

    /// `replayRequest` is the `afterSeq` to ask for when a live event revealed a gap.
    mutating func accept(_ e: GloveEvent, now: Date) -> (accepted: Bool, replayRequest: UInt32?) {
        resetIfRebooted(e.bootId)
        if e.seq <= highestContiguous || seenAbove.contains(e.seq) {
            return (false, nil)
        }
        // e.seq > highestContiguous here, so the subtraction cannot underflow.
        let gap = !e.replay && e.seq - highestContiguous > 1
        seenAbove.insert(e.seq)
        compact()

        var request: UInt32?
        if gap {
            let allowed: Bool
            if let last = lastGapReplay {
                allowed = now.timeIntervalSince(last) >= EventProcessor.replayInterval
            } else {
                allowed = true
            }
            if allowed {
                lastGapReplay = now
                request = highestContiguous
            }
        }
        return (true, request)
    }

    /// Call with the first STATE after each `.ready`. `missed` counts events that fell out of the ring.
    mutating func onFirstState(_ s: GloveState) -> (replayAfter: UInt32?, missed: Int) {
        resetIfRebooted(s.bootId)

        var missed = 0
        let last = s.lastEventSeq
        let oldest = last > EventProcessor.ringSize ? last - EventProcessor.ringSize : 0
        if highestContiguous < oldest {
            let seen = seenAbove.filter { $0 <= oldest }.count
            missed = Int(oldest - highestContiguous) - seen
            highestContiguous = oldest
            seenAbove = seenAbove.filter { $0 > oldest }
            compact()
        }

        let replayAfter: UInt32? = last > highestContiguous ? highestContiguous : nil
        return (replayAfter, missed)
    }

    private mutating func resetIfRebooted(_ newBootId: UInt16) {
        guard bootId != newBootId else { return }
        bootId = newBootId
        highestContiguous = 0
        seenAbove = []
        lastGapReplay = nil
    }

    private mutating func compact() {
        while highestContiguous < UInt32.max, seenAbove.remove(highestContiguous + 1) != nil {
            highestContiguous += 1
        }
    }
}
