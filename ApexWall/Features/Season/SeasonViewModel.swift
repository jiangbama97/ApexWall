import Foundation
import Observation

public enum StandingsMode: String, CaseIterable, Identifiable {
    case drivers
    case constructors

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .drivers: return "车手积分榜"
        case .constructors: return "车队积分榜"
        }
    }
}

@Observable
@MainActor
public final class SeasonViewModel {
    public private(set) var snapshot: SeasonSnapshot?
    public private(set) var isLoading: Bool = false
    public private(set) var errorMessage: String?

    public var standingsMode: StandingsMode = .drivers
    public var isTimetableExpanded: Bool = false

    private let service: JolpicaService
    private var hasLoadedOnce: Bool = false

    public init(service: JolpicaService = JolpicaService()) {
        self.service = service
    }

    public func loadIfNeeded() async {
        guard !hasLoadedOnce else { return }
        hasLoadedOnce = true
        await refresh(force: false)
    }

    public func refresh(force: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loaded = try await service.loadSeasonSnapshot(forceRefresh: force)
            self.snapshot = loaded
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public var maxDriverPoints: Double {
        max(1.0, snapshot?.driverStandings.map(\.numericPoints).max() ?? 1.0)
    }

    public var maxConstructorPoints: Double {
        max(1.0, snapshot?.constructorStandings.map(\.numericPoints).max() ?? 1.0)
    }

    public static var appVersionString: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(short) (\(build))"
    }

    public static func formatPoints(_ raw: String, numeric: Double) -> String {
        if numeric.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(numeric))
        }
        return raw
    }
}
