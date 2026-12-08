import Foundation
import SudokuCore

/// How the two scenes read the one navigation truth, `AppModel.path` (PLAN-visionos §4.4). Pure functions,
/// unit-tested in `VisionNavigationTests`.
enum VisionNavigation {
    /// What the hub's navigation stack shows: the path without its game routes.
    static func hubPath(_ path: [Route]) -> [Route] {
        return path.filter { (route: Route) -> Bool in
            if case .game = route { return false }
            return true
        }
    }

    /// What the board scene shows: the game route on top of the path, nil when the top is anything else (home, a
    /// level grid, a picker). 「下一关」 replaces the top route, so the board stays open and swaps games.
    static func boardLaunch(_ path: [Route]) -> GameLaunch? {
        guard let top = path.last, case .game(let launch) = top else { return nil }
        return launch
    }

    /// Every game launch on the path (sessions live exactly as long as their route is on the path).
    static func gameLaunches(_ path: [Route]) -> [GameLaunch] {
        var list: [GameLaunch] = []
        for route in path {
            if case .game(let launch) = route {
                list.append(launch)
            }
        }
        return list
    }

    /// The path after the hub's navigation stack set its own part to `hub` (S1b, §3.1.5): the hub pages are
    /// replaced and every game route of `path` stays, on top and in order, so a back gesture in the hub can never
    /// drop or move the active game route.
    static func path(_ path: [Route], withHubPath hub: [Route]) -> [Route] {
        var result: [Route] = hubPath(hub)
        for route in path {
            if case .game = route {
                result.append(route)
            }
        }
        return result
    }

    /// The path after the board window closed: the game route on top is popped (§4.4 rule 3); any other top is left
    /// alone, so a second close signal changes nothing.
    static func pathAfterBoardClosed(_ path: [Route]) -> [Route] {
        guard boardLaunch(path) != nil else { return path }
        return Array(path.dropLast())
    }
}
