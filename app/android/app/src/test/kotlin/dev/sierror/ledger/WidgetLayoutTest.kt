package dev.sierror.ledger

/** Standalone JVM exercise. Compile with WidgetLayout.kt and run WidgetLayoutTestKt. */
fun main() {
    checkDisclosure()
    val states = WidgetLayout.sizes
    check(states.distinct().size == states.size && states.size <= 16)
    val small = WidgetLayout(100, 48)
    check(!small.stub && !small.details && small.textWidth >= 80)
    check(WidgetLayout(218, 112).let { it.stub && it.details && !it.expanded })
    check(WidgetLayout(300, 142).let { it.stub && it.roomy && it.expanded })
    // Every permitted size can fit at least one responsive layout and all
    // layouts offer two independent 48dp targets whenever a stub is visible.
    var count = 0
    for (width in 100..560) for (height in 48..320) {
        val direct = WidgetLayout(width, height)
        check(direct.textWidth >= 80)
        check(!direct.stub || (direct.bodyWidth >= 48 && width - direct.bodyWidth >= 48 && height >= 48))
        val eligible = states.filter { it.width <= width && it.height <= height }
        check(eligible.isNotEmpty())
        val chosen = eligible.maxBy { it.width * it.height }
        check(chosen.stub == direct.stub)
        check(chosen.details == direct.details)
        check(chosen.expanded == direct.expanded)
        val lines = 2 + (if (direct.details) 1 else 0) + (if (direct.expanded) 1 else 0)
        val available = height - direct.verticalInset * 2 - if (direct.details) 9 else 0
        check(available >= 12 * lines)
        count++
    }
    println("Widget layout checks passed: $count sizes")
}

private fun checkDisclosure() {
    val ticket = TicketData(
        month = false, dark = true, demo = false, date = "2026-12-29",
        masked = false, stale = false, unavailable = false,
        paid = "¥127.00", income = "¥85.00", balance = "−¥42.00",
        remaining = "¥27.00", limit = "¥100.00", percent = 127,
        over = true, weekly = true, english = false
    )
    val large = ticket.copy(paid = "−JP¥123,456,789,012")
    val small = large.describe(WidgetLayout(100, 48), false)
    check(small.amount == "−JP¥123456789012")
    check(small.description.contains(large.paid))
    check(large.describe(WidgetLayout(300, 142), false).amount == large.paid)
    for (layout in WidgetLayout.sizes) {
        val paid = ticket.describe(layout, false)
        check(paid.amount == "¥127.00" && paid.detail.isNotEmpty() == layout.details)
        val monthly = ticket.copy(month = true).describe(layout, false)
        check(monthly.extra.isNotEmpty() == layout.expanded)
        check(monthly.description.contains("−¥42.00"))
        val budget = ticket.describe(layout, true)
        check(budget.title == "本周超出" && budget.amount == "¥27.00")
        check(budget.progress == if (layout.details) 100 else null)
        check(budget.description.contains("127%"))
        check(budget.extra.isNotEmpty() == layout.expanded)
        check(ticket.copy(percent = null).describe(layout, true).amount == "未设置")
        check(ticket.copy(unavailable = true).describe(layout, true).amount == "暂无法折算")
        for (english in listOf(true, false)) {
            for ((month, isBudget) in listOf(false to false, false to true, true to false)) {
                val source = ticket.copy(month = month, english = english)
                // Deliberately leave real amounts in the input. Neither a TalkBack
                // label nor the progress indicator should survive a privacy change.
                val masked = source.copy(masked = true).describe(layout, isBudget)
                check(masked.amount == "••••")
                check(masked.description.contains(if (english) "Amounts hidden" else "金额已隐藏"))
                for (content in listOf(masked, source.copy(stale = true).describe(layout, isBudget),
                    source.copy(unavailable = true).describe(layout, isBudget))) {
                    check(content.progress == null && !content.over && !content.accent)
                    check(content.detail.isEmpty() && content.extra.isEmpty())
                    check("¥" !in content.description && "%" !in content.description)
                }
            }
        }
    }
}
