import Foundation
import Testing

@testable import smallerworld

struct routingTests {
    private static func url(_ path: String) -> URL {
        SmallerWorld.baseURL.appendingPathComponent(path)
    }

    // MARK: segments

    @Test("segments returns cumulative paths, skipping unroutable depths")
    func testSegments() {
        #expect(RouteResolver.segments(of: nil) == [])
        #expect(RouteResolver.segments(of: Self.url("/worlds")) == [])
        #expect(
            RouteResolver.segments(of: Self.url("/worlds/asdf-12-23"))
                == ["/worlds/asdf-12-23"]
        )
        #expect(
            RouteResolver.segments(of: Self.url("/worlds/asdf-12-23/keys"))
                == ["/worlds/asdf-12-23", "/worlds/asdf-12-23/keys"]
        )
        // Other unroutable prefixes from the path configuration.
        #expect(
            RouteResolver.segments(of: Self.url("/world_key_grants/TOKEN"))
                == ["/world_key_grants/TOKEN"]
        )
        #expect(
            RouteResolver.segments(of: Self.url("/posts/abc-123"))
                == ["/posts/abc-123"]
        )
        // Trailing slash should not change the segments.
        #expect(
            RouteResolver.segments(of: Self.url("/worlds/asdf-12-23/"))
                == ["/worlds/asdf-12-23"]
        )
        // Query / fragment should not change the segments.
        #expect(
            RouteResolver.segments(
                of: URL(string: "/worlds/asdf-12-23?invite=xyz", relativeTo: SmallerWorld.baseURL)!
            ) == ["/worlds/asdf-12-23"]
        )
        #expect(
            RouteResolver.segments(
                of: URL(string: "/worlds/asdf-12-23#section", relativeTo: SmallerWorld.baseURL)!
            ) == ["/worlds/asdf-12-23"]
        )
        // Paths the config has no opinion on emit a cumulative path at every depth.
        #expect(
            RouteResolver.segments(of: Self.url("/unknown/abc-123"))
                == ["/unknown", "/unknown/abc-123"]
        )
    }

    // MARK: nextURL

    struct NextURLCase: CustomStringConvertible {
        let from: String?
        let to: String
        let expected: String
        var description: String { "from \(from ?? "nil") to \(to) => \(expected)" }
    }

    @Test(
        "nextURL advances toward to, or retreats to deepest shared ancestor",
        arguments: [
            // Retreat: no shared segments => /worlds (root).
            NextURLCase(from: "/worlds/jordana", to: "/worlds", expected: "/worlds"),
            NextURLCase(from: "/worlds/jordana", to: "/worlds/freddy", expected: "/worlds"),
            // Retreat: shared prefix of length 1 => /worlds/jordana.
            NextURLCase(
                from: "/worlds/jordana/keys",
                to: "/worlds/jordana",
                expected: "/worlds/jordana"
            ),
            // Advance: from is a prefix of to.
            NextURLCase(from: "/worlds", to: "/worlds/jordana", expected: "/worlds/jordana"),
            NextURLCase(
                from: "/worlds/freddy",
                to: "/worlds/freddy/keys",
                expected: "/worlds/freddy/keys"
            ),
            // Advance from nil (cold-start, no current URL) is equivalent to advance from root.
            NextURLCase(from: nil, to: "/worlds/jordana", expected: "/worlds/jordana"),
            // Already at to: returns to.
            NextURLCase(
                from: "/worlds/jordana",
                to: "/worlds/jordana",
                expected: "/worlds/jordana"
            ),
            // Deep cold-start ladder: advance one segment at a time toward a nested target.
            NextURLCase(from: nil, to: "/worlds/jordana/keys", expected: "/worlds/jordana"),
            NextURLCase(from: "/worlds", to: "/worlds/jordana/keys", expected: "/worlds/jordana"),
            NextURLCase(
                from: "/worlds/jordana",
                to: "/worlds/jordana/keys",
                expected: "/worlds/jordana/keys"
            ),
            // Cross-unroutable retreat: shared depth but different unroutable prefix => /worlds.
            NextURLCase(
                from: "/worlds/jordana/keys",
                to: "/worlds/freddy/keys",
                expected: "/worlds"
            ),
            // Other unroutable prefixes behave the same.
            NextURLCase(
                from: "/world_key_grants/T1",
                to: "/worlds",
                expected: "/worlds"
            ),
            NextURLCase(
                from: "/world_key_grants/T1",
                to: "/world_key_grants/T2",
                expected: "/worlds"
            ),
            NextURLCase(
                from: nil,
                to: "/world_key_grants/TOKEN",
                expected: "/world_key_grants/TOKEN"
            ),
        ]
    )
    func testNextUrl(testCase: NextURLCase) {
        let from = testCase.from.map { Self.url($0) }
        let to = Self.url(testCase.to)
        let result = RouteResolver.nextURL(from: from, to: to)
        #expect(result.path == testCase.expected)
        #expect(result.host == SmallerWorld.baseURL.host)
    }

    @Test(arguments: [nil, "/worlds", "/worlds/freddy", "/worlds/freddy/keys", "/worlds/jordana"] as [String?])
    func finalWorldHopPreservesQueryAndPostAnchor(from path: String?) throws {
        let target = try #require(URL(
            string: "/worlds/freddy?filter=a%2Fb&tag=one&tag=two&empty=#post-123",
            relativeTo: SmallerWorld.baseURL
        )?.absoluteURL)
        let from = path.map { Self.url($0) }
        let next = RouteResolver.nextURL(from: from, to: target)

        if path == "/worlds/jordana" {
            #expect(next == SmallerWorld.homeURL)
            #expect(RouteResolver.nextURL(from: next, to: target).absoluteString == target.absoluteString)
        } else {
            #expect(next.absoluteString == target.absoluteString)
        }
    }

    @Test
    func finalRootHopPreservesQueryAndFragment() throws {
        let target = try #require(URL(string: "/worlds?filter=unread#members", relativeTo: SmallerWorld.baseURL))
        let result = RouteResolver.nextURL(from: Self.url("/worlds/freddy"), to: target)
        #expect(result.absoluteString == target.absoluteString)
    }
}

@Suite(.serialized)
@MainActor
struct ColdStartNotificationRoutingTests {
    @Test(arguments: [false, true])
    func routesOnceWhenTheBridgeCompletesOrTheWaitTimesOut(bridgeCompletes: Bool) {
        let coordinator = RouteCoordinator()
        var routeCount = 0
        let timeout = coordinator.waitForInitialPage { routeCount += 1 }

        #expect(routeCount == 0)
        if bridgeCompletes {
            NotificationCenter.default.post(name: .pageLoadComplete, object: nil)
        } else {
            timeout.perform()
        }
        #expect(routeCount == 1)
        #expect(timeout.isCancelled)

        timeout.perform()
        NotificationCenter.default.post(name: .pageLoadComplete, object: nil)
        #expect(routeCount == 1)
    }
}
