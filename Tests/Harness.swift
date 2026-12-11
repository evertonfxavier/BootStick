import Foundation

// A mini harness: `swift test` does not work with the local Command Line Tools, so the tests are a plain
// executable (scripts/test.sh) compiled together with Core and CLI.

struct TestFailure: Error, CustomStringConvertible {
    var description: String
}

private var registry: [(name: String, body: () throws -> Void)] = []

func test(_ name: String, _ body: @escaping () throws -> Void) {
    registry.append((name, body))
}

func expect(
    _ condition: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "condition is false",
    file: StaticString = #fileID, line: UInt = #line
) throws {
    if !(try condition()) { throw TestFailure(description: "\(message()) [\(file):\(line)]") }
}

func expectEqual<T: Equatable>(
    _ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ message: String = "",
    file: StaticString = #fileID, line: UInt = #line
) throws {
    let (x, y) = (try a(), try b())
    if x != y {
        throw TestFailure(description: "\(message.isEmpty ? "" : message + ": ")\(x) != \(y) [\(file):\(line)]")
    }
}

/// Expects `body` to throw an error that satisfies `matches`.
func expectThrows(
    _ body: () throws -> Void, _ matches: (Error) -> Bool = { _ in true }, file: StaticString = #fileID,
    line: UInt = #line
) throws {
    do { try body() } catch {
        if matches(error) { return }
        throw TestFailure(description: "threw an unexpected error: \(error) [\(file):\(line)]")
    }
    throw TestFailure(description: "expected an error, but nothing was thrown [\(file):\(line)]")
}

func makeTempDir(_ tag: String = "bootstick-test") throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
        "\(tag)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func runAllTests(filter: String?) -> Int32 {
    var failed = 0, ran = 0
    for (name, body) in registry {
        if let f = filter, !name.localizedCaseInsensitiveContains(f) { continue }
        ran += 1
        let start = Date()
        do {
            try body()
            print(String(format: "  ✓ %@ (%.2fs)", name, Date().timeIntervalSince(start)))
        } catch {
            failed += 1
            print("  ✗ \(name)\n      \(error)")
        }
    }
    print("\n\(ran - failed)/\(ran) tests passed")
    return failed == 0 ? 0 : 1
}
