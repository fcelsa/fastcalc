//
// Tests the bounded arithmetic grammar used by user-defined functions.
//

import Foundation
import Testing
@testable import FastCalcCore

@Suite("UserFunctionExpressionEvaluator")
struct UserFunctionExpressionEvaluatorTests {
    private let evaluator = UserFunctionExpressionEvaluator()

    @Test func evaluatesArithmeticWithVariable() throws {
        let result = try evaluator.evaluate("(x * 1,22) + 5", x: Decimal(10))
        #expect(result == Decimal(string: "17.2"))
    }

    @Test func supportsBracedVariableAndPrecedence() throws {
        let result = try evaluator.evaluate("2 + {x} * 3^2", x: Decimal(4))
        #expect(result == Decimal(38))
    }

    @Test func supportsUnarySignsAndPercentage() throws {
        let result = try evaluator.evaluate("-x + 50%", x: Decimal(2))
        #expect(result == Decimal(string: "-1.5"))
    }

    @Test func supportsNegativeIntegerExponents() throws {
        let result = try evaluator.evaluate("x^-3", x: Decimal(2))
        #expect(result == Decimal(string: "0.125"))
    }

    @Test func rejectsInvalidAndExecutableSyntax() {
        for expression in [
            "x + process.exit()",
            "valueForKey(x)",
            "x + @sum",
            "2 / 0",
            "2^0.5",
            "2^^3",
            "1.2.3",
            "1'"
        ] {
            #expect(throws: UserFunctionExpressionError.self) {
                try evaluator.evaluate(expression, x: Decimal(2))
            }
        }
    }

    @Test func rejectsExcessiveLengthAndNesting() {
        let excessive = String(repeating: "1+", count: 129) + "1"
        #expect(throws: UserFunctionExpressionError.expressionTooLong) {
            try evaluator.evaluate(excessive, x: Decimal(1))
        }

        let nested = String(repeating: "(", count: 33) + "x" + String(repeating: ")", count: 33)
        #expect(throws: UserFunctionExpressionError.nestingTooDeep) {
            try evaluator.evaluate(nested, x: Decimal(1))
        }
    }

    @Test func rejectsExponentMagnitudeThatCouldExhaustResources() {
        #expect(throws: UserFunctionExpressionError.exponentTooLarge) {
            try evaluator.evaluate("2^1000000", x: Decimal(1))
        }
    }
}
