//
// Tests calculator arithmetic, accumulation, repetition, percent, power, and FIFO behavior.
//

import Foundation
import Testing
@testable import FastCalcCore

@Suite("CalculatorEngine")
struct CalculatorEngineTests {
    // Accumulates operations and recalls the resulting total.
    @Test func automaticAccumulationAndTotalRecall() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("8")
        let first = engine.pressResult(.enter)

        #expect(first.kind == .result)
        #expect(first.value == Decimal(20))

        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("5")
        let second = engine.pressResult(.equals)
        #expect(second.kind == .result)
        #expect(second.value == Decimal(25))

        let total = engine.pressResult(.total)
        #expect(total.kind == .totalRecall)
        #expect(total.value == Decimal(45))
        #expect(engine.snapshot().totalizer == Decimal(0))

        #expect(engine.snapshot().roll.count == 3)
    }

    // Equivalent result keys produce the same state.
    @Test func equivalentResultKeysProduceSameState() {
        let enterEngine = CalculatorEngine()
        _ = enterEngine.inputCharacter("7")
        _ = enterEngine.inputCharacter("+")
        _ = enterEngine.inputCharacter("3")
        _ = enterEngine.pressResult(.enter)

        let equalsEngine = CalculatorEngine()
        _ = equalsEngine.inputCharacter("7")
        _ = equalsEngine.inputCharacter("+")
        _ = equalsEngine.inputCharacter("3")
        _ = equalsEngine.pressResult(.equals)

        let totalEngine = CalculatorEngine()
        _ = totalEngine.inputCharacter("7")
        _ = totalEngine.inputCharacter("+")
        _ = totalEngine.inputCharacter("3")
        _ = totalEngine.pressResult(.total)

        #expect(enterEngine.snapshot().totalizer == Decimal(10))
        #expect(equalsEngine.snapshot().totalizer == Decimal(10))
        #expect(totalEngine.snapshot().totalizer == Decimal(10))
    }

    // Backspace modifies only the current input.
    @Test func backspaceAffectsOnlyCurrentInput() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("3")
        engine.backspace()

        #expect(engine.snapshot().currentInput == "12")

        _ = engine.pressResult(.enter)
        #expect(engine.snapshot().roll.count == 1)

        engine.backspace()
        #expect(engine.snapshot().roll.count == 1)
    }

    // A single delete resets the current calculation while preserving history.
    @Test func singleDeleteResetsCurrentCalculationButKeepsHistory() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("4")
        _ = engine.pressResult(.enter)
        #expect(engine.snapshot().roll.count == 1)
        #expect(engine.snapshot().totalizer == Decimal(4))

        _ = engine.inputCharacter("9")
        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("1")

        let outcome = engine.pressDelete()
        #expect(outcome == .singleReset)
        #expect(engine.snapshot().roll.count == 1)
        #expect(engine.snapshot().currentInput == "")
        #expect(engine.snapshot().pendingOperator == nil)
        #expect(engine.snapshot().totalizer == Decimal(0))
    }

    // A double delete clears the full calculation state.
    @Test func doubleDeleteClearsEverything() {
        let engine = CalculatorEngine(deleteThreshold: 1.0)

        _ = engine.inputCharacter("4")
        _ = engine.pressResult(.enter)
        #expect(engine.snapshot().roll.count == 1)

        let firstDelete = engine.pressDelete(at: Date(timeIntervalSince1970: 100))
        let secondDelete = engine.pressDelete(at: Date(timeIntervalSince1970: 100.3))

        #expect(firstDelete == .singleReset)
        #expect(secondDelete == .fullClear)
        #expect(engine.snapshot().roll.count == 0)
        #expect(engine.snapshot().totalizer == Decimal(0))
    }

    // Percent without a pending operator divides by one hundred.
    @Test func percentWithoutPendingOperatorDividesByHundred() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("0")
        let percent = engine.applyPercent()

        #expect(percent == Decimal(string: "0.2"))
        #expect(engine.snapshot().currentInput == "0.2")
    }

    // Percent with a pending operator uses the register as its base.
    @Test func percentWithPendingOperatorUsesRegisterAsBase() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")

        let percent = engine.applyPercent()
        #expect(percent == Decimal(2))

        let result = engine.pressResult(.enter)
        #expect(result.value == Decimal(22))
    }

    // Multiplication followed by percent returns the standalone percentage value.
    @Test func multiplyPercentThenResultReturnsStandalonePercentage() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("*")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("%")

        let result = engine.pressResult(.equals)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(string: "6.25"))
    }

    // Addition can continue from a standalone percentage result.
    @Test func standalonePercentageCanBeUsedForSubsequentAddition() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("*")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("%")
        _ = engine.pressResult(.equals)

        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("1")
        let result = engine.pressResult(.enter)

        #expect(result.kind == .result)
        #expect(result.value == Decimal(string: "7.25"))
    }

    // Division followed by percent divides by the converted percentage.
    @Test func dividePercentThenResultDividesByConvertedPercentage() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("/")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("%")

        let result = engine.pressResult(.equals)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(string: "100"))
    }

    // Addition can continue from a division-percentage result.
    @Test func divisionPercentResultCanBeUsedForSubsequentAddition() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("/")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("%")
        _ = engine.pressResult(.equals)

        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("5")
        let result = engine.pressResult(.enter)

        #expect(result.kind == .result)
        #expect(result.value == Decimal(string: "105"))
    }

    // Recalling the total starts a new calculation and resets the accumulator.
    @Test func recalledTotalCanStartNewOperationAndResetsAccumulator() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("8")
        _ = engine.pressResult(.enter)

        let total = engine.pressResult(.equals)
        #expect(total.kind == .totalRecall)
        #expect(total.value == Decimal(20))
        #expect(engine.snapshot().totalizer == Decimal(0))

        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("5")
        let next = engine.pressResult(.enter)

        #expect(next.value == Decimal(25))
        #expect(engine.snapshot().totalizer == Decimal(25))
    }

    // A repeated result without an operator is ignored.
    @Test func repeatedResultWithoutOperatorIsIgnored() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("9")
        let first = engine.pressResult(.enter)
        #expect(first.kind == .result)

        let second = engine.pressResult(.equals)
        #expect(second.kind == .ignored)
        #expect(engine.snapshot().roll.count == 1)
    }

    // A new left operand reuses the previous multiplication operand.
    @Test func repeatedMultiplicationUsesPreviousRightOperand() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("6")
        _ = engine.inputCharacter("*")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter(".")
        _ = engine.inputCharacter("4")
        let first = engine.pressResult(.equals)

        #expect(first.kind == .result)
        #expect(first.value == Decimal(string: "152.4"))

        _ = engine.inputCharacter("7")
        let repeated = engine.pressResult(.equals)

        #expect(repeated.kind == .result)
        #expect(repeated.value == Decimal(string: "177.8"))
        #expect(repeated.repeatedOperation?.op == .multiply)
        #expect(repeated.repeatedOperation?.rhsExpression == "25.4")
    }

    // A new left operand reuses the previous division operand.
    @Test func repeatedDivisionUsesPreviousRightOperand() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("8")
        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("/")
        _ = engine.inputCharacter("9")
        let first = engine.pressResult(.equals)

        #expect(first.kind == .result)
        #expect(first.value == Decimal(9))

        _ = engine.inputCharacter("7")
        _ = engine.inputCharacter("2")
        let repeated = engine.pressResult(.equals)

        #expect(repeated.kind == .result)
        #expect(repeated.value == Decimal(8))
    }

    // Repetition is limited to multiplication and division.
    @Test func repeatedResultAfterAdditionDoesNotReusePreviousOperation() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("6")
        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("4")
        let first = engine.pressResult(.equals)

        #expect(first.kind == .result)
        #expect(first.value == Decimal(10))

        _ = engine.inputCharacter("7")
        let next = engine.pressResult(.equals)

        #expect(next.kind == .result)
        #expect(next.value == Decimal(7))
    }

    // The repeated-operation display preserves the explicit right operand.
    @Test func repeatedOperationRollExpressionKeepsFullTypedRightOperand() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("6")
        _ = engine.inputCharacter("*")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter(".")
        _ = engine.inputCharacter("4")
        _ = engine.inputCharacter("0")
        _ = engine.pressResult(.equals)

        _ = engine.inputCharacter("7")
        _ = engine.pressResult(.equals)

        let snapshot = engine.snapshot()
        #expect(snapshot.roll.count == 2)
        #expect(snapshot.roll[1].expression == "7 * 25.40 [equals]")
    }

    // A result at startup is ignored.
    @Test func resultAtStartupIsIgnored() {
        let engine = CalculatorEngine()

        let event = engine.pressResult(.enter)
        #expect(event.kind == .ignored)
        #expect(engine.snapshot().roll.isEmpty)
        #expect(engine.snapshot().totalizer == Decimal(0))
    }

    // Chained division and multiplication preserve the internal fractional value.
    @Test func chainedDivisionThenMultiplicationKeepsFractionalInternalValue() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter(".")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("/")
        _ = engine.inputCharacter("3")
        let first = engine.pressResult(.enter)

        #expect(first.kind == .result)
        #expect(first.value > Decimal(string: "0.7333")!)
        #expect(first.value < Decimal(string: "0.7334")!)

        _ = engine.inputCharacter("*")
        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("5")
        let second = engine.pressResult(.enter)

        #expect(second.kind == .result)
        #expect(second.value > Decimal(string: "10.999")!)
        #expect(second.value < Decimal(11))
    }

    // Roll output remains limited to eight fractional digits.
    @Test func divisionResultUsesEightFractionDigitsInRollOutput() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter(".")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("/")
        _ = engine.inputCharacter("3")
        _ = engine.pressResult(.enter)

        let snapshot = engine.snapshot()
        #expect(snapshot.roll.count == 1)
        #expect(snapshot.roll[0].output == "0.73333333")
    }

    // Result without a right operand confirms the current addition partial.
    @Test func pendingAdditionWithoutRightOperandKeepsCurrentPartial() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("+")

        let result = engine.pressResult(.enter)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(200))
    }

    // Delta percent computes the relative change between two values.
    @Test func deltaPercentComputesRelativeChange() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("9")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("D")
        _ = engine.inputCharacter("8")
        _ = engine.inputCharacter("5")

        let result = engine.pressResult(.equals)
        #expect(result.kind == .result)
        #expect(result.value > Decimal(string: "-10.53")!)
        #expect(result.value < Decimal(string: "-10.52")!)
    }

    // Delta-percent results can be used as the base for later operations.
    @Test func deltaPercentResultCanBeUsedForSubsequentAddition() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("D")
        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.pressResult(.enter)

        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("5")
        let result = engine.pressResult(.enter)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(15))
    }

    // Power accepts negative integer exponents.
    @Test func powerWithNegativeIntegerExponentIsComputed() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("^")
        _ = engine.inputCharacter("-")
        _ = engine.inputCharacter("3")

        let result = engine.pressResult(.equals)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(string: "0.125"))
    }

    // Non-integer power exponents leave the base unchanged.
    @Test func powerWithNonIntegerExponentKeepsBaseValue() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("9")
        _ = engine.inputCharacter("^")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter(".")
        _ = engine.inputCharacter("5")

        let result = engine.pressResult(.enter)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(9))
    }

    // Square root is unary and does not require a second operand.
    @Test func squareRootUnaryOperatorComputesOnResult() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("8")
        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("√")

        let result = engine.pressResult(.equals)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(9))
    }

    // A right operand is ignored for a pending square-root operation.
    @Test func squareRootIgnoresRightOperandInput() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("8")
        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("√")
        _ = engine.inputCharacter("4")

        let result = engine.pressResult(.enter)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(9))
    }

    // Result without a right operand confirms the current subtraction partial.
    @Test func pendingSubtractionWithoutRightOperandKeepsCurrentPartial() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("-")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.inputCharacter("-")

        let result = engine.pressResult(.enter)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(75))
    }

    // Result without a right operand confirms the current multiplication partial.
    @Test func pendingMultiplicationWithoutRightOperandKeepsCurrentPartial() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("*")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("*")

        let result = engine.pressResult(.enter)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(200))
    }

    // Minus after a pending operator starts a signed right operand.
    @Test func minusAfterPendingOperatorCreatesSignedRightOperand() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("*")
        _ = engine.inputCharacter("-")

        let afterMinus = engine.snapshot()
        #expect(afterMinus.pendingOperator == .multiply)
        #expect(afterMinus.currentInput == "-")

        _ = engine.inputCharacter("1")
        let result = engine.pressResult(.enter)

        #expect(result.kind == .result)
        #expect(result.value == Decimal(-100))
    }

    // Repeated minus toggles the pending right operand sign.
    @Test func repeatedMinusAfterPendingOperatorTogglesSign() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("*")
        _ = engine.inputCharacter("-")
        _ = engine.inputCharacter("-")

        let afterSecondMinus = engine.snapshot()
        #expect(afterSecondMinus.pendingOperator == .multiply)
        #expect(afterSecondMinus.currentInput == "")

        _ = engine.inputCharacter("1")
        let result = engine.pressResult(.enter)

        #expect(result.kind == .result)
        #expect(result.value == Decimal(100))
    }

    // Result without a right operand confirms the current division partial.
    @Test func pendingDivisionWithoutRightOperandKeepsCurrentPartial() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("/")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("/")

        let result = engine.pressResult(.enter)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(50))
    }

    // Memory enqueue moves a nonzero grand total and preserves its sign.
    @Test func enqueueTotalizerMovesSignedValueToFIFOAndResetsGT() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("-")
        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("5")
        _ = engine.pressResult(.enter)

        #expect(engine.snapshot().totalizer == Decimal(75))
        let enqueued = engine.enqueueTotalizerIfNeeded()

        #expect(enqueued == Decimal(75))
        #expect(engine.snapshot().totalizer == Decimal(0))
        #expect(engine.snapshot().totalizerFIFO == [Decimal(75)])

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("-")
        _ = engine.inputCharacter("3")
        _ = engine.inputCharacter("0")
        _ = engine.inputCharacter("0")
        _ = engine.pressResult(.enter)

        #expect(engine.snapshot().totalizer == Decimal(-100))
        let enqueuedNegative = engine.enqueueTotalizerIfNeeded()
        #expect(enqueuedNegative == Decimal(-100))
        #expect(engine.snapshot().totalizerFIFO == [Decimal(75), Decimal(-100)])
    }

    // Enqueueing a zero grand total has no effect.
    @Test func enqueueTotalizerWithZeroDoesNothing() {
        let engine = CalculatorEngine()

        let enqueuedAtStartup = engine.enqueueTotalizerIfNeeded()
        #expect(enqueuedAtStartup == nil)
        #expect(engine.snapshot().totalizerFIFO.isEmpty)

        _ = engine.inputCharacter("9")
        _ = engine.pressResult(.enter)
        _ = engine.enqueueTotalizerIfNeeded()

        let enqueuedAgain = engine.enqueueTotalizerIfNeeded()
        #expect(enqueuedAgain == nil)
        #expect(engine.snapshot().totalizerFIFO == [Decimal(9)])
    }

    // Enqueueing an arbitrary value leaves the calculation chain unchanged.
    @Test func enqueueArbitraryValueInFIFODoesNotAffectCurrentCalculationState() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("5")
        _ = engine.pressResult(.enter)
        #expect(engine.snapshot().totalizer == Decimal(5))

        _ = engine.inputCharacter("+")
        _ = engine.enqueueValueInFIFO(Decimal(123.45))

        let snapshotAfterEnqueue = engine.snapshot()
        #expect(snapshotAfterEnqueue.totalizer == Decimal(5))
        #expect(snapshotAfterEnqueue.pendingOperator == .add)
        #expect(snapshotAfterEnqueue.totalizerFIFO == [Decimal(123.45)])

        _ = engine.inputCharacter("2")
        let result = engine.pressResult(.enter)
        #expect(result.kind == .result)
        #expect(result.value == Decimal(7))
    }

    // FIFO recall returns values in order and removes them from the queue.
    @Test func recallFromFIFOUsesQueueOrderAndConsumesValues() {
        let engine = CalculatorEngine()

        _ = engine.inputCharacter("1")
        _ = engine.inputCharacter("0")
        _ = engine.pressResult(.enter)
        _ = engine.enqueueTotalizerIfNeeded()

        _ = engine.inputCharacter("2")
        _ = engine.inputCharacter("0")
        _ = engine.pressResult(.enter)
        _ = engine.enqueueTotalizerIfNeeded()

        let firstRecall = engine.recallNextEnqueuedTotalizer()
        #expect(firstRecall == Decimal(10))
        #expect(engine.snapshot().totalizerFIFO == [Decimal(20)])

        _ = engine.inputCharacter("+")
        _ = engine.inputCharacter("5")
        let result = engine.pressResult(.enter)
        #expect(result.value == Decimal(15))

        let secondRecall = engine.recallNextEnqueuedTotalizer()
        #expect(secondRecall == Decimal(20))
        #expect(engine.snapshot().totalizerFIFO.isEmpty)

        let none = engine.recallNextEnqueuedTotalizer()
        #expect(none == nil)
    }

    @Test func rollHistoryIsBoundedToRecentEntries() {
        let engine = CalculatorEngine()

        for _ in 0...600 {
            _ = engine.inputCharacter("1")
            _ = engine.pressResult(.enter)
        }

        #expect(engine.snapshot().roll.count == 512)
    }

    @Test func numericInputIsBounded() {
        let engine = CalculatorEngine()

        for _ in 0..<300 {
            _ = engine.inputCharacter("1")
        }

        #expect(engine.snapshot().currentInput.count == 256)
    }
}
