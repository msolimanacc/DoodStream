package io.github.msolimanacc.doodstream

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.posix.fclose
import platform.posix.fopen
import platform.posix.fread

@OptIn(ExperimentalForeignApi::class)
actual fun readFixture(name: String): String {
    val candidates = listOf(
        "../../spec/fixtures/$name",
        "../../../spec/fixtures/$name",
        "../../../../spec/fixtures/$name",
        "../../../../../spec/fixtures/$name",
        "spec/fixtures/$name",
    )
    for (path in candidates) {
        val file = fopen(path, "rb") ?: continue
        try {
            val out = mutableListOf<Byte>()
            val buffer = ByteArray(4096)
            while (true) {
                val read = buffer.usePinned { pinned ->
                    fread(pinned.addressOf(0), 1uL, buffer.size.toULong(), file).toInt()
                }
                if (read <= 0) break
                for (i in 0 until read) {
                    out += buffer[i]
                }
            }
            return out.toByteArray().decodeToString()
        } finally {
            fclose(file)
        }
    }
    error("Fixture not found: $name")
}
