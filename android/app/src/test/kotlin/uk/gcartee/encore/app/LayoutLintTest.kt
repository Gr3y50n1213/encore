package uk.gcartee.encore.app

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Plan section 24, the rules a source scan can hold (comment lines are skipped):
 * - layouts read insets from the system; nobody types a status bar, cutout or navigation bar
 *   size (section 23, rule 1);
 * - nothing is pinned to the left or right: start and end follow the layout direction;
 * - every file with an endless animation asks reduceMotion().
 */
class LayoutLintTest {
    private class Rule(val why: String, val pattern: Regex, val bad: List<String>, val good: List<String>)

    private val insets = listOf(
        Rule(
            "a system bar's size read from a resource by name",
            Regex("""(status_bar|navigation_bar)_height|getIdentifier\([^)]*"android""""),
            listOf("""getIdentifier("status_bar_height", "dimen", "android")"""),
            listOf("Modifier.statusBarsPadding()"),
        ),
        Rule(
            "a typed system inset",
            Regex("""(?i)\b\w*(status_?bar|nav(igation)?_?bar|system_?bar|cutout|notch|safe_?area|home_?indicator)\w*(height|top|bottom|padding|inset)\w*\s*(:\s*\w+\s*)?=\s*[1-9]"""),
            listOf("private const val STATUS_BAR_HEIGHT_DP = 24", "val navBarPadding: Int = 48", "val cutoutTop = 32.dp"),
            listOf("val navigationBarBottom = WindowInsets.navigationBars.getBottom(density)", "private const val BLOB_INSET_DP = 4"),
        ),
        Rule(
            "WindowInsets built from typed numbers",
            Regex("""\bWindowInsets\(\s*([^)]*[=,(]\s*)?[1-9]\d*"""),
            listOf("WindowInsets(top = 24.dp)", "WindowInsets(0, 48, 0, 0)"),
            listOf("WindowInsets(0)", "WindowInsets(0, 0, 0, 0)"),
        ),
        Rule(
            "the old inset calls, which miss cutouts",
            Regex("""systemWindowInset|stableInset|fitsSystemWindows="true""""),
            listOf("insets.systemWindowInsetTop"),
            listOf("insets.getInsets(Type.systemBars())"),
        ),
    )

    private val direction = listOf(
        Rule(
            "pinned to the left or right",
            Regex("""AbsoluteAlignment|AbsoluteRoundedCornerShape|\.absolute(Offset|Padding)\b|TextAlign\.(Left|Right)\b|Alignment\.(Top|Center|Bottom)(Left|Right)\b|Arrangement\.Absolute"""),
            listOf("Modifier.absolutePadding(left = 4.dp)", "TextAlign.Left", "Alignment.TopRight"),
            listOf("TextAlign.Start", "Alignment.TopEnd"),
        ),
        Rule(
            "a left or right attribute in XML",
            Regex("""android:(layout_margin|padding|drawable|layout_alignParent|layout_to)(Left|Right)|gravity="[^"]*\b(left|right)\b"""),
            listOf("""android:paddingLeft="4dp"""", """android:gravity="center|right""""),
            listOf("""android:paddingStart="4dp""""),
        ),
    )

    private val sources: List<File> by lazy {
        val roots = listOf("src/main", "src/tv", "../wear/src/main").map(::File)
        assertTrue("no sources at ${roots[0].absolutePath}", roots[0].isDirectory)
        roots.flatMap { root -> root.walkTopDown().filter { it.isFile && (it.extension == "kt" || it.extension == "xml") }.toList() }
    }

    private fun code(file: File): List<Pair<Int, String>> = file.readLines().mapIndexedNotNull { i, line ->
        val t = line.trim()
        if (t.startsWith("//") || t.startsWith("*") || t.startsWith("/*") || t.startsWith("<!--")) null else (i + 1) to t
    }

    private fun check(rules: List<Rule>) {
        for (rule in rules) {
            rule.bad.forEach { assertTrue("${rule.why}: should catch $it", rule.pattern.containsMatchIn(it)) }
            rule.good.forEach { assertTrue("${rule.why}: should allow $it", !rule.pattern.containsMatchIn(it)) }
        }
        val found = sources.flatMap { file ->
            code(file).flatMap { (n, line) ->
                rules.filter { it.pattern.containsMatchIn(line) }.map { "${file.path}:$n: ${it.why}: $line" }
            }
        }
        assertEquals(found.joinToString("\n"), 0, found.size)
    }

    @Test
    fun insetsComeFromTheSystem() = check(insets)

    @Test
    fun layoutsFollowTheLayoutDirection() = check(direction)

    @Test
    fun endlessAnimationsAskReduceMotion() {
        val endless = Regex("""\b(rememberInfiniteTransition|infiniteRepeatable)\(""")
        val asks = Regex("""\breduceMotion\(\)|\bstill\b""")
        // The watch app has no reduceMotion(); it is held to the same rule by name.
        val files = sources.filter { f -> f.extension == "kt" && code(f).any { endless.containsMatchIn(it.second) } }
        assertTrue("the scan finds the animations", files.isNotEmpty())
        val deaf = files.filter { f -> code(f).none { asks.containsMatchIn(it.second) } }
        assertEquals("endless animations that never ask: ${deaf.joinToString { it.path }}", 0, deaf.size)
    }
}
