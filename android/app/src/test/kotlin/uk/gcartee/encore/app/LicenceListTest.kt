package uk.gcartee.encore.app

import org.junit.Assert.assertEquals
import org.junit.Test
import uk.gcartee.encore.app.ui.settings.parseShipped

/** About lists what ships: both of the core list's app headings, each library once. */
class LicenceListTest {
    @Test
    fun librariesAddedLaterAreListedAndTheServersAreNot() {
        val text = """
            ## Compiled into the apps (encore-core and encore-dart, every target)
            | Crate | Version | Licence |
            | --- | --- | --- |
            | serde | 1.0.0 | MIT OR Apache-2.0 |
            ## Compiled into the companion server (encore-server)
            | Crate | Version | Licence |
            | --- | --- | --- |
            | axum | 0.8.0 | MIT |
            ## Added in Phase 10 (sound analysis)
            | Crate | Version | Licence |
            | --- | --- | --- |
            | symphonia | 0.6.1 | MPL-2.0 |
            | serde | 1.0.0 | MIT OR Apache-2.0 |
        """.trimIndent()
        assertEquals(listOf("serde", "symphonia"), parseShipped(text).core.map { it.name })
    }
}
