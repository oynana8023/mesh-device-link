package com.devicemesh.mobile

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.util.Log
import java.nio.ByteBuffer

/**
 * AAC-LC 编解码（MediaCodec `audio/mp4a-latm`），对外只用 ADTS 一种形态。
 *
 * 为什么统一 ADTS：线上两端（Windows Media Foundation / Android MediaCodec）
 * 都只认「带 ADTS 头的裸流」，两端各自解析头就能建解码器，不必另开一条信令
 * 传 AudioSpecificConfig。编码器侧 MediaCodec 只吐裸帧 + csd-0（ASC），所以
 * 头由 [Adts] 自己拼；解码器侧的 csd-0 也用同一个 ASC 现造。
 *
 * 整帧粒度：调用方给多少 PCM 就编多少，内部按 1024 样本一帧切，不满一帧的
 * 尾巴留在 [pending] 等下次——返回空数组是正常现象，不是失败。
 */
object Adts {
  private const val SAMPLE_RATES = intArrayOf(
    96000, 88200, 64000, 48000, 44100, 32000, 24000,
    22050, 16000, 12000, 11025, 8000, 7350,
  )

  /** 采样率 → ADTS 采样率索引；不在表内返回 -1。 */
  fun sampleRateIndex(sampleRate: Int): Int =
    SAMPLE_RATES.indexOfFirst { it == sampleRate }

  /** 2 字节的 AudioSpecificConfig（AAC-LC，无显式 SBR）。 */
  fun audioSpecificConfig(sampleRate: Int, channels: Int): ByteArray {
    val index = sampleRateIndex(sampleRate).let { if (it < 0) 4 else it }
    val objectType = 2 and 0x1F // AAC-LC
    val cfg = (objectType shl 11) or (index shl 7) or ((channels and 0x0F) shl 3)
    return byteArrayOf(((cfg shr 8) and 0xFF).toByte(), (cfg and 0xFF).toByte())
  }

  /** 7 字节 ADTS 头；payloadLength 是紧随其后的裸帧字节数。 */
  fun header(
    sampleRate: Int,
    channels: Int,
    payloadLength: Int,
    profile: Int = 1,
  ): ByteArray {
    val index = sampleRateIndex(sampleRate).let { if (it < 0) 4 else it }
    val frameLength = payloadLength + 7
    val ch = channels.coerceIn(1, 2)
    val b = ByteArray(7)
    b[0] = 0xFF.toByte()
    b[1] = 0xF1.toByte() // MPEG-4, layer 0, no CRC
    b[2] = (((profile and 0x03) shl 6) or
      ((index and 0x0F) shl 2) or
      ((ch shr 2) and 0x01)).toByte()
    b[3] = (((ch and 0x03) shl 6) or
      ((frameLength shr 11) and 0x03)).toByte()
    b[4] = ((frameLength shr 3) and 0xFF).toByte()
    b[5] = (((frameLength and 0x07) shl 5) or 0x1F).toByte()
    b[6] = 0xFC.toByte()
    return b
  }

  /** 解析 ADTS 头：[sampleRate, channels, headerLength]；非法头返回 null。 */
  fun parse(data: ByteArray, offset: Int = 0): Triple<Int, Int, Int>? {
    if (data.size - offset < 7) return null
    if ((data[offset].toInt() and 0xFF) != 0xFF) return null
    if ((data[offset + 1].toInt() and 0xF0) != 0xF0) return null
    val index = (data[offset + 2].toInt() shr 2) and 0x0F
    if (index >= SAMPLE_RATES.size) return null
    val ch = ((data[offset + 2].toInt() and 0x01) shl 2) or
      ((data[offset + 3].toInt() shr 6) and 0x03)
    val headerLength = if ((data[offset + 1].toInt() and 0x01) != 0) 7 else 9
    return Triple(SAMPLE_RATES[index], if (ch == 0) 2 else ch, headerLength)
  }

  /** ADTS 头里声明的整帧长度（含头）；非法头返回 0。 */
  fun frameLength(data: ByteArray, offset: Int = 0): Int {
    if (data.size - offset < 7) return 0
    val b3 = data[offset + 3].toInt() and 0xFF
    val b4 = data[offset + 4].toInt() and 0xFF
    val b5 = data[offset + 5].toInt() and 0xFF
    return ((b3 and 0x03) shl 11) or (b4 shl 3) or ((b5 shr 5) and 0x07)
  }
}

/** 上行 AAC 编码器：PCM16 小端进，ADTS 帧出。 */
class AacFrameEncoder {
  companion object {
    private const val TAG = "MeshAacEncoder"
    private const val MIME = "audio/mp4a-latm"
    private const val SAMPLES_PER_FRAME = 1024
  }

  private var codec: MediaCodec? = null
  private var sampleRate = 0
  private var channels = 0
  private var bitrate = 0
  private var pending = ByteArray(0)
  private val bufferInfo = MediaCodec.BufferInfo()

  /** 本机是否有可用 AAC 编码器（只看枚举）。 */
  fun isAvailable(): Boolean = try {
    MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { info ->
      info.isEncoder && info.supportedTypes.any { it.equals(MIME, ignoreCase = true) }
    }
  } catch (e: Exception) {
    Log.w(TAG, "枚举编码器失败", e)
    false
  }

  /** 建编码器；返回 null 表示可用，字符串表示不可用原因。 */
  fun configure(sampleRate: Int, channels: Int, bitrate: Int): String? {
    release()
    if (sampleRate <= 0) return "采样率非法"
    if (Adts.sampleRateIndex(sampleRate) < 0) return "采样率 $sampleRate 不在 ADTS 表内"
    val ch = channels.coerceIn(1, 2)
    val format = MediaFormat.createAudioFormat(MIME, sampleRate, ch).apply {
      setInteger(MediaFormat.KEY_AAC_PROFILE,
        MediaCodecInfo.CodecProfileLevel.AACObjectLC)
      setInteger(MediaFormat.KEY_BIT_RATE, if (bitrate > 0) bitrate else 64000)
      setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
    }
    val created = try {
      MediaCodec.createEncoderByType(MIME)
    } catch (e: Exception) {
      return "创建编码器失败：${e.message}"
    }
    return try {
      created.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
      created.start()
      codec = created
      this.sampleRate = sampleRate
      this.channels = ch
      this.bitrate = bitrate
      pending = ByteArray(0)
      null
    } catch (e: Exception) {
      try {
        created.release()
      } catch (_: Exception) {
      }
      "配置编码器失败：${e.message}"
    }
  }

  /**
   * 编一批 PCM16 小端样本，返回若干条 ADTS 帧（可能为空 = 还没凑够一帧）。
   * 参数变了会自动重建编码器，只丢已有残帧。
   */
  fun encode(pcm: ByteArray, sampleRate: Int, channels: Int, bitrate: Int): ByteArray {
    val ch = channels.coerceIn(1, 2)
    if (sampleRate != this.sampleRate || ch != this.channels ||
      (bitrate > 0 && bitrate != this.bitrate)
    ) {
      val error = configure(sampleRate, ch, bitrate)
      if (error != null) {
        Log.w(TAG, error)
        return ByteArray(0)
      }
    }
    val active = codec ?: return ByteArray(0)
    pending += pcm
    val frameBytes = SAMPLES_PER_FRAME * 2 * ch
    if (pending.size < frameBytes) return ByteArray(0)
    val out = java.io.ByteArrayOutputStream()
    var offset = 0
    while (pending.size - offset >= frameBytes) {
      if (!encodeOne(active, pending.copyOfRange(offset, offset + frameBytes), out)) break
      offset += frameBytes
    }
    pending = if (offset >= pending.size) ByteArray(0)
    else pending.copyOfRange(offset, pending.size)
    return out.toByteArray()
  }

  private fun encodeOne(active: MediaCodec, pcm: ByteArray, out: java.io.ByteArrayOutputStream): Boolean {
    val inputIndex = try {
      active.dequeueInputBuffer(10_000)
    } catch (e: Exception) {
      Log.w(TAG, "取输入缓冲失败", e)
      -1
    }
    if (inputIndex >= 0) {
      val buffer = active.getInputBuffer(inputIndex) ?: return false
      buffer.clear()
      buffer.put(pcm)
      active.queueInputBuffer(inputIndex, 0, pcm.size, 0, 0)
    }
    while (true) {
      val index = try {
        active.dequeueOutputBuffer(bufferInfo, 10_000)
      } catch (e: Exception) {
        Log.w(TAG, "取输出缓冲失败", e)
        return false
      }
      if (index == MediaCodec.INFO_TRY_AGAIN_LATER) return true
      if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) continue
      if (index < 0) continue
      val buffer = active.getOutputBuffer(index) ?: continue
      val size = bufferInfo.size
      if (size > 0 && (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
        val raw = ByteArray(size)
        buffer.position(bufferInfo.offset)
        buffer.get(raw, 0, size)
        out.write(Adts.header(sampleRate, channels, raw.size))
        out.write(raw)
      }
      active.releaseOutputBuffer(index, false)
      if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) continue
      return true
    }
  }

  fun reset() {
    release()
  }

  fun release() {
    codec?.let {
      try {
        it.stop()
      } catch (_: Exception) {
      }
      try {
        it.release()
      } catch (_: Exception) {
      }
    }
    codec = null
    sampleRate = 0
    channels = 0
    bitrate = 0
    pending = ByteArray(0)
  }
}

/** 下行 AAC 解码器：ADTS 帧进，PCM16 小端出。 */
class AacFrameDecoder {
  companion object {
    private const val TAG = "MeshAacDecoder"
    private const val MIME = "audio/mp4a-latm"
  }

  private var codec: MediaCodec? = null
  private var sampleRate = 0
  private var channels = 0
  private val bufferInfo = MediaCodec.BufferInfo()

  val currentSampleRate: Int get() = sampleRate
  val currentChannels: Int get() = channels

  /** 建解码器（按首帧 ADTS 头里的参数）；返回 null 表示成功。 */
  fun start(sampleRate: Int, channels: Int): String? {
    release()
    val format = MediaFormat.createAudioFormat(MIME, sampleRate, channels).apply {
      setByteBuffer("csd-0", ByteBuffer.wrap(Adts.audioSpecificConfig(sampleRate, channels)))
    }
    val created = try {
      MediaCodec.createDecoderByType(MIME)
    } catch (e: Exception) {
      return "创建解码器失败：${e.message}"
    }
    return try {
      created.configure(format, null, null, 0)
      created.start()
      codec = created
      this.sampleRate = sampleRate
      this.channels = channels
      null
    } catch (e: Exception) {
      try {
        created.release()
      } catch (_: Exception) {
      }
      "配置解码器失败：${e.message}"
    }
  }

  /** 解一份 ADTS 流（可含多帧），返回拼好的 PCM16。参数变化自动重建。 */
  fun decode(data: ByteArray): ByteArray {
    val head = Adts.parse(data) ?: return ByteArray(0)
    val (rate, ch, headerLength) = head
    if (codec == null || rate != sampleRate || ch != channels) {
      val error = start(rate, ch)
      if (error != null) {
        Log.w(TAG, error)
        return ByteArray(0)
      }
    }
    val active = codec ?: return ByteArray(0)
    val out = java.io.ByteArrayOutputStream()
    var offset = 0
    while (offset < data.size) {
      val frameLength = Adts.frameLength(data, offset)
      if (frameLength <= headerLength || offset + frameLength > data.size) break
      val payload = data.copyOfRange(offset + headerLength, offset + frameLength)
      feed(active, payload, out)
      offset += frameLength
    }
    drain(active, out, endOfStream = false)
    return out.toByteArray()
  }

  private fun feed(active: MediaCodec, payload: ByteArray, out: java.io.ByteArrayOutputStream) {
    val index = try {
      active.dequeueInputBuffer(10_000)
    } catch (e: Exception) {
      Log.w(TAG, "取输入缓冲失败", e)
      return
    }
    if (index < 0) return
    val buffer = active.getInputBuffer(index) ?: return
    buffer.clear()
    buffer.put(payload)
    active.queueInputBuffer(index, 0, payload.size, 0, 0)
    drain(active, out, endOfStream = false)
  }

  private fun drain(active: MediaCodec, out: java.io.ByteArrayOutputStream, endOfStream: Boolean) {
    while (true) {
      val index = try {
        active.dequeueOutputBuffer(bufferInfo, 0)
      } catch (e: Exception) {
        Log.w(TAG, "取输出缓冲失败", e)
        return
      }
      if (index == MediaCodec.INFO_TRY_AGAIN_LATER) return
      if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) continue
      if (index < 0) continue
      val buffer = active.getOutputBuffer(index)
      if (buffer != null && bufferInfo.size > 0) {
        val pcm = ByteArray(bufferInfo.size)
        buffer.position(bufferInfo.offset)
        buffer.get(pcm, 0, bufferInfo.size)
        out.write(pcm)
      }
      active.releaseOutputBuffer(index, false)
      if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return
    }
  }

  fun reset() {
    release()
  }

  fun release() {
    codec?.let {
      try {
        it.stop()
      } catch (_: Exception) {
      }
      try {
        it.release()
      } catch (_: Exception) {
      }
    }
    codec = null
    sampleRate = 0
    channels = 0
  }
}
