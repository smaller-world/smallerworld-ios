import Foundation
import Testing

@testable import smallerworld

struct RouteResolverTests {
    private static func url(_ path: String) -> URL {
        SmallerWorld.baseURL.appendingPathComponent(path)
    }

    // MARK: segments

    struct SegmentCase {
        let path: String?
        let expected: [String]
    }

    @Test(arguments: [
        SegmentCase(path: nil, expected: []),
        SegmentCase(path: "/worlds", expected: []),
        SegmentCase(path: "/worlds/asdf-12-23", expected: ["/worlds/asdf-12-23"]),
        SegmentCase(
            path: "/worlds/asdf-12-23/keys",
            expected: ["/worlds/asdf-12-23", "/worlds/asdf-12-23/keys"]
        ),
        SegmentCase(path: "/world_key_grants/TOKEN", expected: ["/world_key_grants/TOKEN"]),
        SegmentCase(path: "/posts/abc-123", expected: ["/posts/abc-123"]),
        SegmentCase(path: "/worlds/asdf-12-23/", expected: ["/worlds/asdf-12-23"]),
        SegmentCase(path: "/worlds/asdf-12-23?invite=xyz", expected: ["/worlds/asdf-12-23"]),
        SegmentCase(path: "/worlds/asdf-12-23#section", expected: ["/worlds/asdf-12-23"]),
        SegmentCase(path: "/unknown/abc-123", expected: ["/unknown", "/unknown/abc-123"]),
    ])
    func segmentsSkipUnroutableDepths(testCase: SegmentCase) throws {
        let url = try testCase.path.map { path in
            try #require(URL(string: path, relativeTo: SmallerWorld.baseURL))
        }
        #expect(RouteResolver.segments(of: url) == testCase.expected)
    }

    // MARK: nextURL

    struct NextURLCase: CustomStringConvertible {
        let from: String?
        let to: String
        let expected: String
        var description: String { "from \(from ?? "nil") to \(to) => \(expected)" }
    }

    @Test(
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
    func nextURLReturnsExpectedHop(testCase: NextURLCase) {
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
