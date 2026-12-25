extends TestCase


func test_compact() -> void:
	assert_eq(NumberFormat.compact(0.0), "0")
	assert_eq(NumberFormat.compact(999.0), "999")
	assert_eq(NumberFormat.compact(1234.0), "1,234")
	assert_eq(NumberFormat.compact(12345.0), "12.3K")
	assert_eq(NumberFormat.compact(1500000.0), "1.50M")
	assert_eq(NumberFormat.compact(2.0e9), "2.00B")
	assert_eq(NumberFormat.compact(999999.0), "1.00M", "rounds into next tier")
	assert_eq(NumberFormat.compact(NAN), "0")


func test_money() -> void:
	assert_eq(NumberFormat.money(12.5), "$12.50")
	assert_eq(NumberFormat.money(150.0), "$150")
	assert_eq(NumberFormat.money(25000.0), "$25.0K")
	assert_eq(NumberFormat.money(-3.0), "-$3.00")
	assert_eq(NumberFormat.money_short(162.4), "$162")
	assert_eq(NumberFormat.money_short(4.5), "$4.50")
	assert_eq(NumberFormat.money_short(12500.0), "$12.5K")


func test_duration() -> void:
	TranslationServer.set_locale("en")
	assert_eq(NumberFormat.duration(45.2), "46 s")
	assert_eq(NumberFormat.duration(600.0), "10 min")
	assert_eq(NumberFormat.duration(125.0), "2 min 05 s")
	assert_eq(NumberFormat.duration(5400.0), "1 h 30 min")
	assert_eq(NumberFormat.duration(-3.0), "0 s")
