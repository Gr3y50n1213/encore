package org.rustls.platformverifier

/**
 * What CertificateVerifier.kt asks of its own library's generated BuildConfig: TEST is true
 * only in that project's own tests, and false in every release of it.
 */
internal object BuildConfig {
    const val TEST = false
}
