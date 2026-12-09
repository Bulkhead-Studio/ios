import Testing
@testable import Points

@Suite("GoalCalculator")
struct GoalCalculatorTests {

    @Test("BMR male Mifflin-St Jeor")
    func bmrMale() {
        // 80kg, 180cm, 30yo male: (10×80)+(6.25×180)-(5×30)+5 = 800+1125-150+5 = 1780
        let result = GoalCalculator.bmr(weightKg: 80, heightCm: 180, age: 30, sex: .male)
        #expect(abs(result - 1780) < 1)
    }

    @Test("BMR female Mifflin-St Jeor")
    func bmrFemale() {
        // 65kg, 165cm, 28yo female: (10×65)+(6.25×165)-(5×28)-161 = 650+1031.25-140-161 = 1380.25
        let result = GoalCalculator.bmr(weightKg: 65, heightCm: 165, age: 28, sex: .female)
        #expect(abs(result - 1380.25) < 1)
    }

    @Test("TDEE active multiplier")
    func tdeeActive() {
        let result = GoalCalculator.tdee(weightKg: 80, activityLevel: .active)
        #expect(result == 80 * 33) // 2640
    }

    @Test("Target calories — lose")
    func targetCaloriesLose() {
        let result = GoalCalculator.targetCalories(tdee: 2640, goal: .lose)
        #expect(result == 2240)
    }

    @Test("Suggested points — protein floor")
    func suggestedPointsProteinFloor() {
        let result = GoalCalculator.suggestedPoints(weightKg: 80, targetCalories: 2300)
        #expect(result.protein >= 1.0)
        #expect(result.carb >= 0.5)
        #expect(result.fat >= 0.5)
    }

    @Test("Round to half")
    func roundToHalf() {
        #expect(GoalCalculator.roundToHalf(3.3) == 3.5)
        #expect(GoalCalculator.roundToHalf(3.2) == 3.0)
        #expect(GoalCalculator.roundToHalf(0.1) == 0.0)
    }

    @Test("Cheat meal preset scales with targets")
    func cheatMealPreset() {
        let targets = DayTargets(protein: 6.5, carb: 3.0, fat: 3.0)
        let preset = GoalCalculator.cheatMealPreset(dailyTargets: targets)
        #expect(preset.protein >= 1.0)
        #expect(preset.carb >= 1.0)
        #expect(preset.fat >= 0.5)
    }
}
