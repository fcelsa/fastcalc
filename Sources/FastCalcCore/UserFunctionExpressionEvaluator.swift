//
// Evaluates a bounded arithmetic grammar for user-defined calculator functions.
//

import Foundation

public enum UserFunctionExpressionError: Error, Equatable {
    case expressionTooLong
    case nestingTooDeep
    case invalidCharacter
    case malformedExpression
    case divisionByZero
    case invalidExponent
    case exponentTooLarge
    case invalidResult
}

public struct UserFunctionExpressionEvaluator: Sendable {
    public static let maximumExpressionLength = 256
    private static let maximumNestingDepth = 32
    private static let maximumExponentMagnitude = 1_000

    public init() {}

    public static func bounded(_ expression: String) -> String {
        var result = ""
        var byteCount = 0
        for character in expression {
            let characterByteCount = String(character).utf8.count
            guard byteCount + characterByteCount <= maximumExpressionLength else { break }
            result.append(character)
            byteCount += characterByteCount
        }
        return result
    }

    public func evaluate(_ expression: String, x: Decimal) throws -> Decimal {
        guard expression.count <= Self.maximumExpressionLength,
              expression.utf8.count <= Self.maximumExpressionLength
        else {
            throw UserFunctionExpressionError.expressionTooLong
        }
        guard !expression.isEmpty else {
            throw UserFunctionExpressionError.malformedExpression
        }

        var parser = Parser(expression: expression, variable: x)
        return try parser.parse()
    }
}

private extension UserFunctionExpressionEvaluator {
    struct Parser {
        private let characters: [Character]
        private let variable: Decimal
        private var index = 0
        private var nestingDepth = 0

        init(expression: String, variable: Decimal) {
            self.characters = Array(expression)
            self.variable = variable
        }

        mutating func parse() throws -> Decimal {
            skipWhitespace()
            let value = try parseExpression()
            skipWhitespace()
            guard index == characters.count, !value.isNaN else {
                throw UserFunctionExpressionError.malformedExpression
            }
            return value
        }

        private mutating func parseExpression() throws -> Decimal {
            var value = try parseTerm()

            while true {
                skipWhitespace()
                if consume("+") {
                    let right = try parseTerm()
                    value = try checked(value + right)
                } else if consume("-") {
                    let right = try parseTerm()
                    value = try checked(value - right)
                } else {
                    return value
                }
            }
        }

        private mutating func parseTerm() throws -> Decimal {
            var value = try parseUnary()

            while true {
                skipWhitespace()
                if consume("*") {
                    let right = try parseUnary()
                    value = try checked(value * right)
                } else if consume("/") {
                    let divisor = try parseUnary()
                    guard divisor != 0 else {
                        throw UserFunctionExpressionError.divisionByZero
                    }
                    value = try checked(value / divisor)
                } else {
                    return value
                }
            }
        }

        private mutating func parseUnary() throws -> Decimal {
            try enterNestingLevel()
            defer { nestingDepth -= 1 }

            skipWhitespace()
            if consume("+") {
                return try parseUnary()
            }
            if consume("-") {
                let value = try parseUnary()
                return try checked(-value)
            }
            return try parsePower()
        }

        private mutating func parsePower() throws -> Decimal {
            let base = try parsePostfix()
            skipWhitespace()
            guard consume("^") else {
                return base
            }

            let exponent = try parseUnary()
            return try power(base, exponent: exponent)
        }

        private mutating func parsePostfix() throws -> Decimal {
            var value = try parsePrimary()
            while true {
                skipWhitespace()
                guard consume("%") else { return value }
                value = try checked(value / 100)
            }
        }

        private mutating func parsePrimary() throws -> Decimal {
            skipWhitespace()
            guard let first = peek() else {
                throw UserFunctionExpressionError.malformedExpression
            }

            if first == "(" {
                index += 1
                try enterNestingLevel()
                defer { nestingDepth -= 1 }
                let value = try parseExpression()
                skipWhitespace()
                guard consume(")") else {
                    throw UserFunctionExpressionError.malformedExpression
                }
                return value
            }

            if first == "{" {
                index += 1
                skipWhitespace()
                guard consumeCaseInsensitive("x") else {
                    throw UserFunctionExpressionError.invalidCharacter
                }
                skipWhitespace()
                guard consume("}") else {
                    throw UserFunctionExpressionError.malformedExpression
                }
                return variable
            }

            if isASCIIX(first) {
                index += 1
                return variable
            }

            if isASCIIDigit(first) || first == "." || first == "," {
                return try parseNumber()
            }

            throw UserFunctionExpressionError.invalidCharacter
        }

        private mutating func parseNumber() throws -> Decimal {
            var literal = ""
            var separatorCount = 0
            var digitCount = 0

            while let character = peek() {
                if isASCIIDigit(character) {
                    literal.append(character)
                    digitCount += 1
                    index += 1
                    continue
                }

                if character == "." || character == "," {
                    separatorCount += 1
                    guard separatorCount <= 1 else {
                        throw UserFunctionExpressionError.malformedExpression
                    }
                    literal.append(".")
                    index += 1
                    continue
                }

                if character == "'" {
                    guard digitCount > 0,
                          index + 1 < characters.count,
                          isASCIIDigit(characters[index + 1])
                    else {
                        throw UserFunctionExpressionError.malformedExpression
                    }
                    index += 1
                    continue
                }

                break
            }

            guard digitCount > 0,
                  let value = Decimal(string: literal, locale: Locale(identifier: "en_US_POSIX")),
                  !value.isNaN
            else {
                throw UserFunctionExpressionError.malformedExpression
            }
            return value
        }

        private mutating func power(_ base: Decimal, exponent: Decimal) throws -> Decimal {
            var rounded = Decimal()
            var mutableExponent = exponent
            NSDecimalRound(&rounded, &mutableExponent, 0, .plain)
            guard rounded == exponent else {
                throw UserFunctionExpressionError.invalidExponent
            }

            let roundedNumber = NSDecimalNumber(decimal: rounded)
            let int64Value = roundedNumber.int64Value
            let integerDecimal = NSDecimalNumber(value: int64Value).decimalValue
            guard integerDecimal == rounded,
                  int64Value >= -Int64(UserFunctionExpressionEvaluator.maximumExponentMagnitude),
                  int64Value <= Int64(UserFunctionExpressionEvaluator.maximumExponentMagnitude)
            else {
                throw UserFunctionExpressionError.exponentTooLarge
            }

            if int64Value == 0 {
                return 1
            }
            if base == 0, int64Value < 0 {
                throw UserFunctionExpressionError.divisionByZero
            }

            var remaining = abs(int64Value)
            var factor = base
            var result = Decimal(1)

            while remaining > 0 {
                if remaining.isMultiple(of: 2) == false {
                    result = try checked(result * factor)
                }
                remaining /= 2
                if remaining > 0 {
                    factor = try checked(factor * factor)
                }
            }

            if int64Value < 0 {
                guard result != 0 else {
                    throw UserFunctionExpressionError.divisionByZero
                }
                return try checked(Decimal(1) / result)
            }
            return result
        }

        private func checked(_ value: Decimal) throws -> Decimal {
            guard !value.isNaN else {
                throw UserFunctionExpressionError.invalidResult
            }
            return value
        }

        private mutating func enterNestingLevel() throws {
            nestingDepth += 1
            guard nestingDepth <= UserFunctionExpressionEvaluator.maximumNestingDepth else {
                nestingDepth -= 1
                throw UserFunctionExpressionError.nestingTooDeep
            }
        }

        private func peek() -> Character? {
            guard index < characters.count else { return nil }
            return characters[index]
        }

        private func isASCIIDigit(_ character: Character) -> Bool {
            character.isASCII && character.isNumber
        }

        private func isASCIIX(_ character: Character) -> Bool {
            character == "x" || character == "X"
        }

        private mutating func consume(_ expected: Character) -> Bool {
            guard peek() == expected else { return false }
            index += 1
            return true
        }

        private mutating func consumeCaseInsensitive(_ expected: Character) -> Bool {
            guard let current = peek(),
                  String(current).lowercased() == String(expected).lowercased()
            else {
                return false
            }
            index += 1
            return true
        }

        private mutating func skipWhitespace() {
            while let current = peek(), current.isWhitespace {
                index += 1
            }
        }
    }
}
