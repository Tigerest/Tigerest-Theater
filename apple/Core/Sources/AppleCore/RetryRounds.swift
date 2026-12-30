import Foundation
import Network

/// A server that could not be reached is asked again by itself while its failure is looked at, and what failed is done
/// once more when it answers. Only the question who it is goes out for that: no sign-in, no mark, no report, no film.
@MainActor public final class RetryRounds {
    public enum State: Sendable { case asking, waiting, offline }
    private struct Plan { let ask: () async -> RetrySchedule.End, say: (String) -> Void, again: () -> Void }
    private var schedule = RetrySchedule(), plan: Plan?, loop: Task<Void, Never>?
    /// What failed is being done again: should it fail once more, the waits go on from where they were.
    private var trying = false
    private var monitor: NWPathMonitor?, path: NWPath?
    private let now: () -> Double, sleep: (Double) async throws -> Void, watchesNetwork: Bool

    public init(watchesNetwork: Bool = true, now: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime },
                sleep: @escaping (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.watchesNetwork = watchesNetwork; self.now = now; self.sleep = sleep
    }

    public static func words(_ state: State) -> String {
        switch state {
        case .asking: "服务器没有回应，正在再试…"
        case .waiting: "连不上服务器。可能没有开机，或者网络断了。会自动再试。"
        case .offline: "没有连上网络，连上以后会自动再试。"
        }
    }
    public var active: Bool { plan != nil }

    /// The failure can be seen. In the background, or with something else in front of it, nothing is asked.
    public var watched = false {
        didSet {
            guard watched != oldValue else { return }
            if watched { run() } else if !schedule.running { loop?.cancel(); loop = nil }
        }
    }

    /// What was tried got no answer (`ServerCheck.unreachable`). `say` gets the words to show, now and when they change.
    public func failed(_ error: any Error, ask: @escaping () async -> RetrySchedule.End, say: @escaping (String) -> Void, again: @escaping () -> Void) {
        loop?.cancel(); loop = nil
        let offline = Self.offline(error)
        if !trying || schedule.running { schedule = RetrySchedule() }
        trying = false
        // The attempt that failed was a question itself.
        if schedule.ask(.failure, at: now()) == .start { schedule.ended(offline ? .offline : .silent, at: now()) }
        plan = Plan(ask: ask, say: say, again: again)
        say(Self.words(offline ? .offline : .waiting))
        watchNetwork()
        run()
    }
    /// The viewer goes another way, or tries it themself.
    public func stop() {
        loop?.cancel(); loop = nil; plan = nil; trying = false; schedule = RetrySchedule()
        monitor?.cancel(); monitor = nil; path = nil
    }
    /// It worked again.
    public func through() {
        guard trying || plan != nil else { return }
        stop()
    }
    /// Another network, or one at all.
    func networkChanged() {
        guard plan != nil, watched, loop == nil || !schedule.running, schedule.ask(.network, at: now()) == .start else { return }
        loop?.cancel(); loop = Task { [weak self] in await self?.round() }
    }

    private func run() {
        guard watched, loop == nil, plan != nil else { return }
        loop = Task { [weak self] in
            while let self, !Task.isCancelled, self.plan != nil {
                let wait = self.schedule.next - self.now()
                if wait > 0 { do { try await self.sleep(wait) } catch { return } }
                guard !Task.isCancelled else { return }
                switch self.schedule.ask(.timer, at: self.now(), watched: self.watched) {
                case .start: await self.round(); return
                case .wait where self.watched: continue
                default: return
                }
            }
        }
    }
    private func round() async {
        guard let plan else { return }
        plan.say(Self.words(.asking))
        let end = await plan.ask()
        guard !Task.isCancelled, self.plan != nil else { return }
        loop = nil
        guard watched || end != .there else {
            // It answered while nobody looked: asked anew when somebody does.
            schedule = RetrySchedule(); plan.say(Self.words(.waiting)); return
        }
        schedule.ended(end, at: now())
        if end == .there {
            self.plan = nil; trying = true
            plan.again()
        } else {
            plan.say(Self.words(end == .offline ? .offline : .waiting))
            run()
        }
    }

    private func watchNetwork() {
        guard watchesNetwork, monitor == nil else { return }
        let monitor = NWPathMonitor(); self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self, self.monitor === monitor else { return }
                let before = self.path; self.path = path
                // The first word is how things are, not a change.
                guard let before, path.status == .satisfied, before.status != .satisfied || before.availableInterfaces.first != path.availableInterfaces.first else { return }
                self.networkChanged()
            }
        }
        monitor.start(queue: .main)
    }
    private static func offline(_ error: any Error) -> Bool { [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains((error as? URLError)?.code) }

    /// Asks one of these addresses who it is. Any answer counts, a refusal and a doubtful certificate too: those are for the viewer.
    public static func ask(_ addresses: [String], _ who: (String) async throws -> Void) async -> RetrySchedule.End {
        var end = RetrySchedule.End.silent
        for address in addresses {
            do { try await who(address); return .there }
            catch where ServerCheck.unreachable(error) { end = offline(error) ? .offline : .silent }
            catch is CancellationError { return .silent }
            catch { return (error as? URLError)?.code == .cancelled ? .silent : .there }
        }
        return end
    }
}
