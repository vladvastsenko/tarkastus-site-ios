import XCTest
@testable import TarkastusSite

final class DriveListingTests: XCTestCase {
    func testNormalListing() throws {
        var listing = DriveListingGuard()
        try listing.accept("page-2")
        try listing.accept("page-3")
        try listing.accept(nil)
    }

    func testRepeatedOrEmptyContinuationFailsClosed() throws {
        var repeated = DriveListingGuard()
        try repeated.accept("page-2")
        XCTAssertThrowsError(try repeated.accept("page-2"))
        var empty = DriveListingGuard()
        XCTAssertThrowsError(try empty.accept(""))
    }

    func testListingLimitDoesNotReturnPartialResults() throws {
        var full = DriveListingGuard()
        for i in 1..<100 { try full.accept("page-\(i)") }
        XCTAssertThrowsError(try full.accept("one-more"))
        var complete = DriveListingGuard()
        for i in 1..<100 { try complete.accept("page-\(i)") }
        try complete.accept(nil)
    }
}
