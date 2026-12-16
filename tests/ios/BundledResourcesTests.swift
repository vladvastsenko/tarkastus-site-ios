import XCTest
import UIKit
@testable import TarkastusSite

final class BundledResourcesTests: XCTestCase {
    func testBrandArtworkIsActuallyBundled() {
        for name in ["SiteWelcome", "SiteHeaderIcon"] {
            guard let image = UIImage(named: name) else {
                XCTFail("Missing brand asset: " + name)
                continue
            }
            XCTAssertGreaterThan(image.size.width, 0)
            XCTAssertGreaterThan(image.size.height, 0)
        }
    }

    func testLanguageResourcesAreActuallyBundled() {
        let suite = Set("en fi sv nb da et lv lt ru de fr es it pl nl pt cs sk hu ro bg hr sl el uk".split(separator: " ").map(String.init))
        XCTAssertEqual(Set(SiteLabels.languages), suite.union(["is"]))
        XCTAssertEqual(SiteLabels.languages.count, SiteLabels.flags.count)
        XCTAssertEqual(Set(SiteLabels.rows.keys), suite.union(["is"]))
        for code in SiteLabels.languages {
            XCTAssertEqual(SiteLabels.rows[code]?.count, 394, code)
            XCTAssertNotEqual(SiteLabels.languageName(code), "—", code)
        }
    }
}
