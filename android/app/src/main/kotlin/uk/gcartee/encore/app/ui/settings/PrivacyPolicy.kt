package uk.gcartee.encore.app.ui.settings

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.Toast

/** The privacy policy (board 19, item 7): the repository's PRIVACY.md. */
internal const val PRIVACY_URL = "https://github.com/Gr3y50n1213/encore/blob/main/PRIVACY.md"

/** Opens it in the browser. A device with none (some TVs) is told the address instead. */
internal fun openPrivacyPolicy(context: Context) {
    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(PRIVACY_URL)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
        .onFailure { Toast.makeText(context, "Read it on another device: $PRIVACY_URL", Toast.LENGTH_LONG).show() }
}
