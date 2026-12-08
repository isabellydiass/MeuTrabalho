// Minimal assertion runner for Macs with Command Line Tools only (no XCTest runtime).
// The same test methods remain compatible with XCTest in a full Xcode installation.
import Foundation

class XCTestCase {
    func setUpWithError() throws {}
    func tearDownWithError() throws {}
}
struct XCTSkip: Error { let message: String; init(_ message: String) { self.message = message } }
struct TestAssertionFailure: Error {}
enum LocalTests {
    static var failures = 0
    static var passed = 0
    static var skipped = 0
    static func fail(_ text: String, file: StaticString, line: UInt) {
        failures += 1
        print("FAIL \(file):\(line): \(text)")
    }
    @MainActor static func run(_ name: String, _ test: XCTestCase, _ body: () throws -> Void) {
        let previous = failures
        var wasSkipped = false
        do {
            try test.setUpWithError()
            try body()
        } catch let error as XCTSkip {
            wasSkipped = true
            skipped += 1; print("SKIP \(name): \(error.message)")
        } catch is TestAssertionFailure {
            // XCTUnwrap already reported the failed assertion.
        } catch { fail("\(name): \(error)", file: #file, line: #line) }
        do { try test.tearDownWithError() }
        catch { fail("\(name) teardown: \(error)", file: #file, line: #line) }
        if failures == previous && !wasSkipped { passed += 1; print("PASS \(name)") }
    }
}
func XCTFail(_ message: String = "Falha", file: StaticString = #file, line: UInt = #line) { LocalTests.fail(message, file: file, line: line) }
func XCTAssertTrue(_ expression: @autoclosure () throws -> Bool, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { if try !expression() { XCTFail("Expected true. \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error). \(message)", file: file, line: line) }
}
func XCTAssertFalse(_ expression: @autoclosure () throws -> Bool, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { if try expression() { XCTFail("Expected false. \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error). \(message)", file: file, line: line) }
}
func XCTAssertEqual<T: Equatable>(_ lhs: @autoclosure () throws -> T, _ rhs: @autoclosure () throws -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { let a = try lhs(); let b = try rhs(); if a != b { XCTFail("\(a) != \(b). \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error). \(message)", file: file, line: line) }
}
func XCTAssertNotEqual<T: Equatable>(_ lhs: @autoclosure () throws -> T, _ rhs: @autoclosure () throws -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { if try lhs() == rhs() { XCTFail("Expected different values. \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error). \(message)", file: file, line: line) }
}
func XCTAssertNil<T>(_ expression: @autoclosure () throws -> T?, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { if try expression() != nil { XCTFail("Expected nil. \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error). \(message)", file: file, line: line) }
}
func XCTAssertNotNil<T>(_ expression: @autoclosure () throws -> T?, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { if try expression() == nil { XCTFail("Expected non-nil. \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error). \(message)", file: file, line: line) }
}
func XCTUnwrap<T>(_ expression: @autoclosure () throws -> T?, _ message: String = "", file: StaticString = #file, line: UInt = #line) throws -> T {
    if let value = try expression() { return value }
    XCTFail("Unwrap failed. \(message)", file: file, line: line)
    throw TestAssertionFailure()
}
func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line, _ handler: (Error) -> Void = { _ in }) {
    do { _ = try expression(); XCTFail("Expected error. \(message)", file: file, line: line) } catch { handler(error) }
}
func XCTAssertNoThrow<T>(_ expression: @autoclosure () throws -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { _ = try expression() } catch { XCTFail("Unexpected error: \(error). \(message)", file: file, line: line) }
}
func XCTAssertLessThanOrEqual<T: Comparable>(_ lhs: @autoclosure () throws -> T, _ rhs: @autoclosure () throws -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { if try lhs() > rhs() { XCTFail("Expected <=. \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error)", file: file, line: line) }
}
func XCTAssertGreaterThan<T: Comparable>(_ lhs: @autoclosure () throws -> T, _ rhs: @autoclosure () throws -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { if try lhs() <= rhs() { XCTFail("Expected >. \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error)", file: file, line: line) }
}
func XCTAssertGreaterThanOrEqual<T: Comparable>(_ lhs: @autoclosure () throws -> T, _ rhs: @autoclosure () throws -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    do { if try lhs() < rhs() { XCTFail("Expected >=. \(message)", file: file, line: line) } }
    catch { XCTFail("Unexpected error: \(error)", file: file, line: line) }
}
