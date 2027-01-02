package io.github.msolimanacc.doodstream

import java.io.File

actual fun readFixture(name: String): String {
    val candidates = listOf(
        File("../../spec/fixtures/$name"),
        File("spec/fixtures/$name"),
    )
    val file = candidates.firstOrNull { it.isFile }
        ?: error("Fixture not found: $name (cwd=${File(".").absolutePath})")
    return file.readText(Charsets.UTF_8)
}
