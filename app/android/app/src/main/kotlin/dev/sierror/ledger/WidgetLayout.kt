package dev.sierror.ledger

// Size boundaries are in dp, independent of grid cells and display density.
// Keeping this part Android-free lets the JVM test every resize combination.
internal data class WidgetLayout(val width: Int, val height: Int) {
    val stub: Boolean = width >= 184 && height >= 48
    val bodyWidth: Int = width - if (stub) 66 else 0
    val narrow: Boolean = bodyWidth < 148
    val details: Boolean = height >= 86
    val expanded: Boolean = height >= 130
    val roomy: Boolean = bodyWidth >= 180
    val horizontalInset: Int = when {
        bodyWidth < 112 -> 9
        narrow -> 12
        else -> 16
    }
    val verticalInset: Int = when {
        height < 60 -> 3
        !details -> 6
        expanded -> 13
        else -> 9
    }
    val textWidth: Int = bodyWidth - horizontalInset - if (stub) 5 else horizontalInset

    companion object {
        // RemoteViews picks the best fitting layout, including on rotation.
        // The smallest variant is also a safe fallback for unusual launchers.
        val sizes = listOf(
            WidgetLayout(88, 40), WidgetLayout(88, 86), WidgetLayout(88, 130),
            WidgetLayout(184, 48), WidgetLayout(184, 86), WidgetLayout(184, 130),
            WidgetLayout(246, 48), WidgetLayout(246, 86), WidgetLayout(246, 130)
        )
    }
}

internal data class TicketData(
    val month: Boolean,
    val dark: Boolean,
    val demo: Boolean,
    val date: String,
    val masked: Boolean,
    val stale: Boolean,
    val unavailable: Boolean,
    val paid: String,
    val income: String,
    val balance: String,
    val remaining: String,
    val limit: String,
    val percent: Long?,
    val over: Boolean,
    val weekly: Boolean,
    val english: Boolean
) {
    val monthNumber get() = date.substring(5, 7).toIntOrNull() ?: 1
    val dayNumber get() = date.substring(8).toIntOrNull() ?: 1

    fun describe(layout: WidgetLayout, budget: Boolean): WidgetContent {
        val words = { zh: String, en: String -> if (english) en else zh }
        val visible = !masked && !stale && !unavailable
        val budgetReady = visible && percent != null
        val progress = budget && budgetReady && layout.details
        val subject = when {
            !budget -> if (month) words("本月支出", "Month spent") else words("今日支出", "Today spent")
            !budgetReady -> if (weekly) words("周预算", "Week budget") else words("月预算", "Month budget")
            else -> (if (weekly) words("本周", "Week · ") else words("本月", "Month · ")) +
                (if (over) words("超出", "Over") else words("剩余", "Left"))
        }
        val title = when {
            demo -> words("示例 · ", "Demo · ") + subject
            !month && !budget && layout.roomy && layout.details ->
                "${monthNumber}/${dayNumber}  ·  $subject"
            else -> subject
        }
        val amount = when {
            masked -> "••••"
            unavailable -> words("暂无法折算", "Unavailable")
            stale -> words("打开刷新", "Refresh")
            budget && !budgetReady -> words("未设置", "Not set")
            budget -> remaining
            else -> paid
        }
        val detail = when {
            !visible -> ""
            budget -> percent?.let { words("已用 $it%", "$it% used") }.orEmpty()
            else -> words("收入  ", "Income  ") + income
        }
        val companion = when {
            !visible -> ""
            budget && budgetReady && limit.isNotEmpty() -> words("预算  ", "Limit  ") + limit
            month -> words("结余  ", "Net  ") + balance
            else -> ""
        }
        val join = !layout.expanded && layout.roomy && companion.isNotEmpty() && !budget
        val detailLine = if (join) "$detail   ·   $companion" else detail
        val purpose = when {
            budget -> words("查看预算", "View budget")
            month -> words("查看报告", "View report")
            else -> words("查看今日小票", "View today")
        }
        val spoken = if (masked) words("金额已隐藏", "Amounts hidden") else amount
        val description = listOf(title, spoken, detail, companion, purpose)
            .filter { it.isNotEmpty() }.joinToString("，")
        // Preserve every digit before shrinking long values. TalkBack still
        // gets the fully grouped original, including its currency and sign.
        val fitted = if (amount.length * 6 > layout.textWidth) amount.replace(",", "") else amount
        return WidgetContent(
            title, fitted,
            if (layout.details) detailLine else "",
            if (layout.expanded) companion else "",
            if (progress) percent.coerceIn(0, 100).toInt() else null,
            budget && budgetReady, budget && budgetReady && over,
            description
        )
    }
}

internal data class WidgetContent(
    val title: String,
    val amount: String,
    val detail: String,
    val extra: String,
    val progress: Int?,
    val accent: Boolean,
    val over: Boolean,
    val description: String
)
