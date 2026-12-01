package uk.gcartee.encore.wear

/**
 * Debug builds only: the Mixes tile as a locked watch draws it. An emulator can't be locked
 * and still show a tile, so CI's screenshots use this one (android/ci/showcase.sh).
 */
class LockedTileService : MixesTileService() {
    override fun locked(): Boolean = true
}
