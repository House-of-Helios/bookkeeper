import XCTest
@testable import BookkeeperCore

final class TokenClassifierTests: XCTestCase {

    func test_prefixedRethIsStillEth() {
        XCTAssertEqual(TokenClassifier.kind(for: "rock.reth"), .ethFamily)
        XCTAssertEqual(TokenClassifier.kind(for: "rETH"), .ethFamily)
        XCTAssertEqual(TokenClassifier.kind(for: "RETH"), .ethFamily)
    }

    func test_stackedWrappersAreStillEth() {
        XCTAssertEqual(TokenClassifier.kind(for: "aEthLidowstETH"), .ethFamily)
        XCTAssertEqual(TokenClassifier.kind(for: "wstETH"), .ethFamily)
    }

    func test_everyLiquidStakingTokenCountsAsEth() {
        for s in ["rETH", "stETH", "wstETH", "cbETH", "frxETH", "sfrxETH",
                  "ETHx", "swETH", "osETH", "ankrETH", "mETH", "LsETH"] {
            XCTAssertEqual(TokenClassifier.kind(for: s), .ethFamily, "\(s) tracks ether")
        }
    }

    func test_everyRestakingTokenCountsAsEth() {
        for s in ["weETH", "ezETH", "eETH", "pufETH", "rsETH", "amphrETH", "rswETH"] {
            XCTAssertEqual(TokenClassifier.kind(for: s), .ethFamily, "\(s) tracks ether")
        }
    }

    func test_plainEtherAndItsWrappers() {
        for s in ["ETH", "eth", "WETH"] {
            XCTAssertEqual(TokenClassifier.kind(for: s), .ethFamily)
        }
    }

    func test_dollarStablecoins() {
        for s in ["USDC", "USDT", "DAI", "FRAX", "LUSD", "GHO", "crvUSD",
                  "USDe", "USDS", "PYUSD", "BOLD", "USND", "TUSD", "DOLA", "MIM"] {
            XCTAssertEqual(TokenClassifier.kind(for: s), .stablecoin, "\(s) is a dollar")
        }
    }

    func test_yieldBearingStableWrappersAreStillStable() {
        for s in ["sDAI", "sUSDe", "sFRAX", "aUSDC"] {
            XCTAssertEqual(TokenClassifier.kind(for: s), .stablecoin, "\(s) redeems for dollars")
        }
    }

    func test_ordinaryTokensAreNotMiscounted() {
        for s in ["UNI", "GTC", "PEAR", "XMR", "SC", "ARB", "OP", "LINK", "AAVE"] {
            XCTAssertEqual(TokenClassifier.kind(for: s), .other, "\(s) is neither")
        }
    }

    func test_aTickerMerelyEndingInEthIsNotEth() {
        XCTAssertEqual(TokenClassifier.kind(for: "SHIBETH"), .other)
        XCTAssertEqual(TokenClassifier.kind(for: "MYETH"), .other)
    }

    func test_normalizationStripsPunctuationAndCase() {
        XCTAssertEqual(TokenClassifier.normalize("rock.reth"), "ROCKRETH")
        XCTAssertEqual(TokenClassifier.normalize("sfrxETH"), "SFRXETH")
        XCTAssertEqual(TokenClassifier.normalize(""), "")
    }

    func test_anEmptyOrPunctuationOnlySymbolIsNotClassified() {
        XCTAssertEqual(TokenClassifier.kind(for: ""), .other)
        XCTAssertEqual(TokenClassifier.kind(for: "..."), .other)
    }
}
