package cn.yokawa.biyin

import android.content.ContentResolver
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.OutputStream

/**
 * m4a（AAC）→ mp3 转码。
 *
 * 解码用系统自带的 MediaCodec（不额外占体积），编码用内置的 LAME
 * （arm64 下 strip 完约 300KB），最后手写 ID3v2.3 标签。
 * Android 的 MediaMuxer 不支持 mp3 容器，所以标签只能自己一个字节一个字节拼。
 */
object Mp3Encoder {

    init {
        System.loadLibrary("mp3jni")
    }

    private external fun nativeCreate(sampleRate: Int, channels: Int, bitrate: Int): Long
    private external fun nativeEncode(handle: Long, pcm: ShortArray, samplesPerChannel: Int): ByteArray
    private external fun nativeFlush(handle: Long): ByteArray
    private external fun nativeClose(handle: Long)

    /**
     * 转码一个本地 m4a 到 SAF 里的 mp3。
     * 返回写入的 mp3 数据字节数（不含 ID3 头）。
     */
    fun transcode(
        source: File,
        target: Uri,
        resolver: ContentResolver,
        title: String,
        artist: String,
        cover: File?,
    ): Long {
        val extractor = MediaExtractor()
        extractor.setDataSource(source.absolutePath)

        var trackIndex = -1
        var mime = ""
        for (i in 0 until extractor.trackCount) {
            val format = extractor.getTrackFormat(i)
            val type = format.getString(MediaFormat.KEY_MIME) ?: continue
            if (type.startsWith("audio/")) {
                trackIndex = i
                mime = type
                break
            }
        }
        if (trackIndex < 0) {
            extractor.release()
            throw IllegalStateException("这个文件里没有音频轨道")
        }

        extractor.selectTrack(trackIndex)
        val format = extractor.getTrackFormat(trackIndex)
        val sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)

        val codec = MediaCodec.createDecoderByType(mime)
        codec.configure(format, null, null, 0)
        codec.start()

        val handle = nativeCreate(sampleRate, channels, 192)
        if (handle == 0L) {
            codec.stop()
            codec.release()
            extractor.release()
            throw IllegalStateException("MP3 编码器初始化失败")
        }

        val output = resolver.openOutputStream(target)
            ?: throw IllegalStateException("无法写入目标文件夹")

        var total = 0L
        try {
            output.use { out ->
                // 标签放在最前面，播放器一读到就有歌名和封面
                out.write(buildId3(title, artist, cover))

                val info = MediaCodec.BufferInfo()
                var inputDone = false
                var outputDone = false

                while (!outputDone) {
                    if (!inputDone) {
                        val inIndex = codec.dequeueInputBuffer(10_000)
                        if (inIndex >= 0) {
                            val buffer = codec.getInputBuffer(inIndex)!!
                            val size = extractor.readSampleData(buffer, 0)
                            if (size < 0) {
                                codec.queueInputBuffer(
                                    inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(inIndex, 0, size, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }

                    val outIndex = codec.dequeueOutputBuffer(info, 10_000)
                    when {
                        outIndex >= 0 -> {
                            if (info.size > 0) {
                                val buffer = codec.getOutputBuffer(outIndex)!!
                                buffer.position(info.offset)
                                buffer.limit(info.offset + info.size)
                                val pcm = ShortArray(info.size / 2)
                                buffer.asShortBuffer().get(pcm)
                                val chunk = nativeEncode(handle, pcm, pcm.size / channels)
                                if (chunk.isNotEmpty()) {
                                    out.write(chunk)
                                    total += chunk.size
                                }
                            }
                            codec.releaseOutputBuffer(outIndex, false)
                            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                                outputDone = true
                            }
                        }
                        // 输出格式变化（采样率/声道）不用管：LAME 已按源参数初始化
                        outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> Unit
                    }
                }

                val tail = nativeFlush(handle)
                if (tail.isNotEmpty()) {
                    out.write(tail)
                    total += tail.size
                }
                out.flush()
            }
        } finally {
            nativeClose(handle)
            codec.stop()
            codec.release()
            extractor.release()
        }
        return total
    }

    // ---------- ID3v2.3 ----------

    private fun buildId3(title: String, artist: String, cover: File?): ByteArray {
        val frames = ByteArrayOutputStream()
        frames.write(textFrame("TIT2", title))
        frames.write(textFrame("TPE1", artist))
        frames.write(textFrame("TSSE", "千律"))

        if (cover != null && cover.exists()) {
            try {
                val bytes = cover.readBytes()
                if (bytes.size > 16) {
                    val mime = if (bytes[0] == 0xFF.toByte() && bytes[1] == 0xD8.toByte()) {
                        "image/jpeg"
                    } else {
                        "image/png"
                    }
                    val body = ByteArrayOutputStream()
                    body.write(0) // 编码：ISO-8859-1
                    body.write(mime.toByteArray(Charsets.ISO_8859_1))
                    body.write(0) // mime 结束
                    body.write(3) // 图片类型：封面正面
                    body.write(0) // 描述为空
                    body.write(bytes)
                    frames.write(frame("APIC", body.toByteArray()))
                }
            } catch (_: Exception) {
                // 封面坏了不影响导出，跳过
            }
        }

        val payload = frames.toByteArray()
        val head = ByteArrayOutputStream()
        head.write(byteArrayOf(0x49, 0x44, 0x33, 3, 0, 0)) // "ID3" v2.3
        head.write(syncSafe(payload.size))
        head.write(payload)
        return head.toByteArray()
    }

    private fun textFrame(id: String, value: String): ByteArray {
        val body = ByteArrayOutputStream()
        body.write(1) // UTF-16 带 BOM
        body.write(0xFF)
        body.write(0xFE)
        body.write(value.toByteArray(Charsets.UTF_16LE))
        return frame(id, body.toByteArray())
    }

    private fun frame(id: String, body: ByteArray): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(id.toByteArray(Charsets.US_ASCII))
        val size = body.size
        out.write(byteArrayOf(
            (size ushr 24).toByte(),
            (size ushr 16).toByte(),
            (size ushr 8).toByte(),
            size.toByte(),
        ))
        out.write(byteArrayOf(0, 0)) // 标志位
        out.write(body)
        return out.toByteArray()
    }

    private fun syncSafe(size: Int): ByteArray = byteArrayOf(
        ((size ushr 21) and 0x7F).toByte(),
        ((size ushr 14) and 0x7F).toByte(),
        ((size ushr 7) and 0x7F).toByte(),
        (size and 0x7F).toByte(),
    )
}
