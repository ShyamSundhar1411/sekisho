import XCTest

@testable import Fixture

final class GreeterTests: XCTestCase {
    func testGreetsByName() {
        XCTAssertEqual(Greeter.greet("sekisho"), "hello, sekisho")
    }
}
