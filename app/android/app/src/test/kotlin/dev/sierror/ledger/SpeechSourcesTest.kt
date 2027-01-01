package dev.sierror.ledger

import java.net.URI

/** JVM only. A redirect must never change the service the user chose. */
fun main() {
    val primary = SpeechSource.MODELSCOPE
    val backup = SpeechSource.GITHUB
    check(SpeechSource.fromAction("download") == primary)
    check(SpeechSource.fromAction("github") == backup)
    for (input in listOf(null, true, "import", "GITHUB", primary.url, "other")) {
        check(SpeechSource.fromAction(input) == null)
    }
    val cdn = URI("https://cdn-lfs-cn-1.modelscope.cn/prod/lfs-objects/14/91/" +
        primary.sha256.drop(4) + "?part=sample")
    val github = URI("https://release-assets.githubusercontent.com/github-production-release-asset/" +
        "1517769300/9ffbaf78-002a-4bc2-b379-717db4ee0737?part=sample")
    check(primary.origin.host == "modelscope.cn" && primary.origin.path.endsWith("2026-06-05.tar.bz2"))
    check(backup.origin.host == "github.com" && backup.origin.path.endsWith("Ledger-voice-xasr-v1.zip"))
    check(primary.permits(cdn) && backup.permits(github))
    check(!primary.permits(github) && !backup.permits(cdn))
    check(!primary.permits(backup.origin) && !backup.permits(primary.origin))
    check(!primary.permits(cdn.resolve("/prod/lfs-objects/other")))
    check(!backup.permits(github.resolve("/github-production-release-asset/1/file")))

    for (source in SpeechSource.values()) {
        check(source.permits(source.origin))
        check(source.acceptsLength(null) && source.acceptsLength(source.size.toString()))
        check(!source.acceptsLength((source.size + 1).toString()))
        check(!source.acceptsLength((source.size - 1).toString()))
        check(!source.acceptsLength("invalid"))
        check(!source.permits(source.origin.resolve("/different/file")))
        check(!source.permits(URI(source.url + "?target=other")))
        check(source.sha256.matches(Regex("[0-9a-f]{64}")))
        for (target in listOf(source.origin, if (source == primary) cdn else github)) {
            val url = target.toString()
            val host = target.host
            fun authority(value: String) = URI(url.replace(host, value))
            check(source.permits(authority("$host:443")))
            check(!source.permits(authority("$host:80")))
            check(!source.permits(authority("$host:8443")))
            check(!source.permits(authority("name:password@$host")))
            check(!source.permits(authority("$host@other.invalid")))
            check(!source.permits(authority("$host.invalid")))
            check(!source.permits(authority("other.$host")))
            check(!source.permits(URI(url.replace("https:", "http:"))))
            check(!source.permits(URI("$url#fragment")))
        }
    }
    println("Speech source checks passed")
}
