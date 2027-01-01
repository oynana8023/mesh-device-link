package com.devicemesh.mobile

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import android.os.Bundle
import android.util.Log
import java.nio.ByteBuffer

/**
 * 出站 H.264 编码：RGBA_8888 帧进，Annex-B 码流出。
 *
 * 为什么是 RGBA 而不是 YUV：上行的画面来自 `MediaProjection → VirtualDisplay →
 * ImageReader(RGBA_8888)`，投影出来的就是这个格式；系统不会替我们转 YUV，
 * 所以转换在我们这层做（BT.601 limited range，和 Windows 侧 `ScaleBgraToNv12`
 * 同一套系数，两端颜色才对得上）。
 *
 * 保守配置：硬编 `video/avc`，优先 `COLOR_FormatYUV420SemiPlanar`（NV12，一次
 * 线性写就行），拿不到就退 `COLOR_FormatYUV420Flexible`（按 Image 的 plane
 * 跨距逐行写）。参数集（SPS/PPS）从 `outputFormat` 的 csd-0 / csd-1 取，首个
 * 输出块里若还没有 SPS 就补在前面——否则对端（Windows Media Foundation）拿不到
 * 参数集只能黑屏。任何一步失败都如实返回 false / 回调 onFailure，由上层回落
 * JPEG，绝不发「说是 H.264 其实是 JPEG」的帧。
 */
class H264FrameEncoder {
  companion object {
    private const val TAG = "MeshH264Encoder"
    private const val MIME = MediaFormat.MIMETYPE_VIDEO_AVC

    // BT.601 limited range 的定点系数（16.16 定标），与桌面侧转换口径一致。
    private const val Y_R = 66
    private const val Y_G = 129
    private const val Y_B = 25
    private const val U_R = -38
    private const val U_G = -74
    private const val U_B = 112
    private const val V_R = 112
    private const val V_G = -94
    private const val V_B = -18
  }

  /** 编码成功一帧：Annex-B 数据 + 是否关键帧。 */
  var onEncoded: ((ByteArray, Boolean) -> Unit)? = null

  /** 编码运行中失败（上层据此回落 JPEG 并记原因）。 */
  var onFailure: ((String) -> Unit)? = null

  private var codec: MediaCodec? = null
  private var width = 0
  private var height = 0
  private var useSemiPlanar = true
  private var started = false
  private var csd: ByteArray? = null
  private var frameIndex = 0L
  private val bufferInfo = MediaCodec.BufferInfo()

  /** 本机是否有可用的 H.264 编码器（只看枚举，不建实例）。 */
  fun isAvailable(): Boolean = try {
    encoderName() != null
  } catch (e: Exception) {
    Log.w(TAG, "枚举编码器失败", e)
    false
  }

  /**
   * 建编码器。返回 null 表示可用，返回字符串表示不可用原因（直接进诊断日志）。
   */
  fun configure(width: Int, height: Int, bitrate: Int, fps: Int): String? {
    release()
    if (width <= 0 || height <= 0) return "目标尺寸非法"
    // NV12 / YUV420 都要求宽高为偶数，奇数尺寸系统会直接拒。
    val w = width and 1.inv()
    val h = height and 1.inv()
    if (w <= 0 || h <= 0) return "目标尺寸非法"
    val name = encoderName() ?: return "本机没有可用的 H.264 编码器"
    val caps = try {
      MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
        .firstOrNull { it.name == name }
        ?.getCapabilitiesForType(MIME)
    } catch (e: Exception) {
      null
    }
    val colorFormats = caps?.colorFormats ?: IntArray(0)
    val semiPlanar = colorFormats.contains(
      MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar,
    ) || colorFormats.contains(
      MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Planar,
    ) == false && colorFormats.contains(
      MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
    ) == false
    val flexible = colorFormats.contains(
      MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
    )
    if (!semiPlanar && !flexible) {
      return "编码器不支持 NV12 / YUV420Flexible（$colorFormats）"
    }
    val colorFormat = if (semiPlanar) {
      MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar
    } else {
      MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible
    }

    return try {
      val format = MediaFormat.createVideoFormat(MIME, w, h)
      format.setInteger(
        MediaFormat.KEY_BIT_RATE,
        if (bitrate in 100_000..20_000_000) bitrate else 2_000_000,
      )
      format.setInteger(MediaFormat.KEY_FRAME_RATE, if (fps in 1..60) fps else 15)
      format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
      format.setInteger(MediaFormat.KEY_COLOR_FORMAT, colorFormat)
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
        try {
          format.setInteger(
            MediaFormat.KEY_BITRATE_MODE,
            MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR,
          )
        } catch (_: Exception) {
          // 有的编码器只认 VBR：不设就是用默认，画质差一点但不致命。
        }
      }
      val created = MediaCodec.createByCodecName(name)
      created.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
      created.start()
      codec = created
      this.width = w
      this.height = h
      useSemiPlanar = semiPlanar
      started = true
      frameIndex = 0
      csd = null
      null
    } catch (e: Exception) {
      Log.w(TAG, "建立 H.264 编码器失败", e)
      release()
      "建立 H.264 编码器失败：${e.message ?: e.javaClass.simpleName}"
    }
  }

  /**
   * 编码一帧 RGBA。返回 false 表示这一帧没编成（调用方该回落 JPEG）。
   *
   * `buffer` / `rowStride` / `pixelStride` 来自 `ImageReader` 的 plane：行跨距常带
   * 对齐填充，不能假设等于 width*4。
   */
  @Synchronized
  fun encodeRgba(
    buffer: ByteBuffer,
    pixelStride: Int,
    rowStride: Int,
    frameWidth: Int,
    frameHeight: Int,
    timestampMs: Long,
  ): Boolean {
    val active = codec ?: return false
    if (!started) return false
    if (pixelStride < 4 || rowStride < pixelStride * frameWidth) return false

    val inputIndex = try {
      active.dequeueInputBuffer(2_000)
    } catch (e: Exception) {
      fail("取编码输入缓冲失败：${e.message}")
      return false
    }
    if (inputIndex < 0) return false

    val fed = try {
      if (useSemiPlanar) {
        val target = active.getInputBuffer(inputIndex) ?: return false
        target.clear()
        if (!fillNv12(target, buffer, pixelStride, rowStride, frameWidth, frameHeight)) {
          active.queueInputBuffer(inputIndex, 0, 0, 0, 0)
          return false
        }
        val ptsUs = frameIndex * 1000L * 1000L / 15
        active.queueInputBuffer(inputIndex, 0, target.position(), ptsUs, 0)
        frameIndex++
        true
      } else {
        val image = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
          active.getInputImage(inputIndex)
        } else {
          null
        }
        if (image == null) {
          active.queueInputBuffer(inputIndex, 0, 0, 0, 0)
          fail("编码器未提供输入画面")
          return false
        }
        fillFlexibleImage(image, buffer, pixelStride, rowStride, frameWidth, frameHeight)
        val ptsUs = frameIndex * 1000L * 1000L / 15
        active.queueInputBuffer(inputIndex, 0, image.planes[0].buffer.capacity(), ptsUs, 0)
        frameIndex++
        true
      }
    } catch (e: Exception) {
      fail("喂入编码数据失败：${e.message}")
      false
    }
    if (!fed) return false
    drain()
    return true
  }

  /**
   * 编码一帧 YUV_420_888（Camera2 直接给的格式）。返回 false 表示没编成。
   *
   * 相机这条路本来是让 HAL 直接出 JPEG 的；要发 H.264 就得自己拿 YUV 喂编码器。
   * YUV 三平面的 rowStride / pixelStride 跟机型有关（有些机型的 U/V 是交错存、
   * pixelStride 为 2），所以逐行按 stride 取，不能假设紧凑排列。
   */
  @Synchronized
  fun encodeYuv420(image: android.media.Image, timestampMs: Long): Boolean {
    val active = codec ?: return false
    if (!started) return false
    val frameWidth = image.width
    val frameHeight = image.height
    if (frameWidth <= 0 || frameHeight <= 0) return false
    val planes = image.planes
    if (planes.size < 3) return false

    val inputIndex = try {
      active.dequeueInputBuffer(2_000)
    } catch (e: Exception) {
      fail("取编码输入缓冲失败：${e.message}")
      return false
    }
    if (inputIndex < 0) return false

    val fed = try {
      if (useSemiPlanar) {
        val target = active.getInputBuffer(inputIndex) ?: return false
        target.clear()
        if (!fillNv12FromYuv(target, planes, frameWidth, frameHeight)) {
          active.queueInputBuffer(inputIndex, 0, 0, 0, 0)
          return false
        }
        val ptsUs = frameIndex * 1000L * 1000L / 15
        active.queueInputBuffer(inputIndex, 0, target.position(), ptsUs, 0)
        frameIndex++
        true
      } else {
        val outImage = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
          active.getInputImage(inputIndex)
        } else {
          null
        }
        if (outImage == null) {
          active.queueInputBuffer(inputIndex, 0, 0, 0, 0)
          fail("编码器未提供输入画面")
          return false
        }
        fillFlexibleFromYuv(outImage, planes, frameWidth, frameHeight)
        val ptsUs = frameIndex * 1000L * 1000L / 15
        active.queueInputBuffer(
          inputIndex,
          0,
          outImage.planes[0].buffer.capacity(),
          ptsUs,
          0,
        )
        frameIndex++
        true
      }
    } catch (e: Exception) {
      fail("喂入编码数据失败：${e.message}")
      false
    }
    if (!fed) return false
    drain()
    return true
  }

  /** 请求下一个输出帧为关键帧（对端丢参考帧 / 新接入时用）。 */
  @Synchronized
  fun requestKeyFrame() {
    val active = codec ?: return
    try {
      val params = Bundle()
      params.putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
      active.setParameters(params)
    } catch (e: Exception) {
      Log.w(TAG, "请求关键帧失败", e)
    }
  }

  @Synchronized
  fun release() {
    val active = codec
    codec = null
    started = false
    if (active != null) {
      try {
        active.stop()
      } catch (_: Exception) {
        // 已停止 / 已异常时 stop 也会抛，忽略。
      }
      try {
        active.release()
      } catch (_: Exception) {
        // 同上。
      }
    }
    csd = null
    frameIndex = 0
  }

  /** 取编码输出：可能一次出多块（尤其关键帧被拆包），逐块交给回调。 */
  private fun drain() {
    val active = codec ?: return
    while (true) {
      val outIndex = try {
        active.dequeueOutputBuffer(bufferInfo, 0)
      } catch (e: Exception) {
        fail("取编码输出失败：${e.message}")
        return
      }
      if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
        readCsd(active)
        continue
      }
      if (outIndex < 0) return
      val keyFrame =
        (bufferInfo.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0 ||
          (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
      var payload: ByteArray? = null
      if (bufferInfo.size > 0) {
        val buffer = try {
          active.getOutputBuffer(outIndex)
        } catch (_: Exception) {
          null
        }
        if (buffer != null) {
          buffer.position(bufferInfo.offset)
          buffer.limit(bufferInfo.offset + bufferInfo.size)
          val out = ByteArray(bufferInfo.size)
          buffer.get(out)
          payload = if (hasSps(out)) out else prependCsd(out)
        }
      }
      try {
        active.releaseOutputBuffer(outIndex, false)
      } catch (_: Exception) {
        // 释放失败不影响已取到的数据。
      }
      if (payload != null && payload.isNotEmpty()) {
        onEncoded?.invoke(payload, keyFrame)
      }
    }
  }

  private fun readCsd(active: MediaCodec) {
    try {
      val format = active.outputFormat
      val sps = format.getByteBuffer("csd-0")?.let { toArray(it) }
      val pps = format.getByteBuffer("csd-1")?.let { toArray(it) }
      if (sps != null && pps != null && sps.isNotEmpty() && pps.isNotEmpty()) {
        val merged = ByteArray(sps.size + pps.size)
        System.arraycopy(sps, 0, merged, 0, sps.size)
        System.arraycopy(pps, 0, merged, sps.size, pps.size)
        csd = merged
      }
    } catch (e: Exception) {
      Log.w(TAG, "读取编码参数集失败", e)
    }
  }

  private fun toArray(buffer: ByteBuffer): ByteArray {
    val copy = buffer.duplicate()
    val out = ByteArray(copy.remaining())
    copy.get(out)
    return out
  }

  /** 该块里是否已经带 SPS（NAL type 7），带了就不重复补参数集。 */
  private fun hasSps(data: ByteArray): Boolean {
    var i = 0
    while (i + 4 < data.size) {
      val startCode = data[i] == 0.toByte() && data[i + 1] == 0.toByte() &&
        ((data[i + 2] == 1.toByte()) ||
          (data[i + 2] == 0.toByte() && data[i + 3] == 1.toByte()))
      if (startCode) {
        val headerAt = if (data[i + 2] == 1.toByte()) i + 3 else i + 4
        if (headerAt < data.size) {
          val nalType = data[headerAt].toInt() and 0x1F
          if (nalType == 7) return true
        }
      }
      i++
    }
    return false
  }

  private fun prependCsd(payload: ByteArray): ByteArray {
    val params = csd ?: return payload
    val merged = ByteArray(params.size + payload.size)
    System.arraycopy(params, 0, merged, 0, params.size)
    System.arraycopy(payload, 0, merged, params.size, payload.size)
    return merged
  }

  /** RGBA → 连续 NV12（Y 平面 + UV 交错），面积平均取色度。 */
  private fun fillNv12(
    target: ByteBuffer,
    source: ByteBuffer,
    pixelStride: Int,
    rowStride: Int,
    frameWidth: Int,
    frameHeight: Int,
  ): Boolean {
    val w = minOf(frameWidth, width)
    val h = minOf(frameHeight, height)
    if (w <= 0 || h <= 0) return false
    val size = width * height * 3 / 2
    if (target.capacity() < size) return false

    val src = source.duplicate()
    val yPlane = ByteArray(width * height)
    val uvPlane = ByteArray(width * height / 2)
    val base = src.position()

    for (y in 0 until h) {
      var rowAt = base + y * rowStride
      val yRow = y * width
      for (x in 0 until w) {
        val at = rowAt + x * pixelStride
        if (at + 3 >= src.capacity()) break
        val r = src.get(at).toInt() and 0xFF
        val g = src.get(at + 1).toInt() and 0xFF
        val b = src.get(at + 2).toInt() and 0xFF
        val luma = ((Y_R * r + Y_G * g + Y_B * b) shr 8) + 16
        yPlane[yRow + x] = luma.coerceIn(0, 255).toByte()
      }
      // 超宽部分（对齐填充区）用最后有效像素延伸，避免右侧出现黑边。
      for (x in w until width) {
        yPlane[yRow + x] = yPlane[yRow + w - 1]
      }
      rowAt = 0
    }
    // 高度不足时复制最后一行，避免下半屏发黑。
    for (y in h until height) {
      System.arraycopy(yPlane, (h - 1) * width, yPlane, y * width, width)
    }

    var uvAt = 0
    for (y in 0 until height step 2) {
      for (x in 0 until width step 2) {
        var sumU = 0
        var sumV = 0
        for (dy in 0 until 2) {
          for (dx in 0 until 2) {
            val px = x + dx
            val py = y + dy
            val at = base + py * rowStride + px * pixelStride
            if (at + 3 >= src.capacity()) continue
            val r = src.get(at).toInt() and 0xFF
            val g = src.get(at + 1).toInt() and 0xFF
            val b = src.get(at + 2).toInt() and 0xFF
            sumU += ((U_R * r + U_G * g + U_B * b) shr 8) + 128
            sumV += ((V_R * r + V_G * g + V_B * b) shr 8) + 128
          }
        }
        uvPlane[uvAt] = (sumU / 4).coerceIn(0, 255).toByte()
        uvPlane[uvAt + 1] = (sumV / 4).coerceIn(0, 255).toByte()
        uvAt += 2
      }
    }

    target.clear()
    target.put(yPlane)
    target.put(uvPlane)
    return true
  }

  /** 写 `COLOR_FormatYUV420Flexible` 的输入画面：按 plane 跨距逐行拉过去。 */
  private fun fillFlexibleImage(
    image: android.media.Image,
    source: ByteBuffer,
    pixelStride: Int,
    rowStride: Int,
    frameWidth: Int,
    frameHeight: Int,
  ) {
    val w = minOf(frameWidth, image.width)
    val h = minOf(frameHeight, image.height)
    val src = source.duplicate()
    val base = src.position()
    val yPlane = image.planes[0]
    val uPlane = image.planes[1]
    val vPlane = image.planes[2]
    val yOut = yPlane.buffer
    val uOut = uPlane.buffer
    val vOut = vPlane.buffer

    for (y in 0 until h) {
      for (x in 0 until w) {
        val at = base + y * rowStride + x * pixelStride
        if (at + 3 >= src.capacity()) break
        val r = src.get(at).toInt() and 0xFF
        val g = src.get(at + 1).toInt() and 0xFF
        val b = src.get(at + 2).toInt() and 0xFF
        val luma = (((Y_R * r + Y_G * g + Y_B * b) shr 8) + 16).coerceIn(0, 255)
        yOut.put(y * yPlane.rowStride + x * yPlane.pixelStride, luma.toByte())
        if (x % 2 == 0 && y % 2 == 0) {
          val cu = (((U_R * r + U_G * g + U_B * b) shr 8) + 128).coerceIn(0, 255)
          val cv = (((V_R * r + V_G * g + V_B * b) shr 8) + 128).coerceIn(0, 255)
          uOut.put((y / 2) * uPlane.rowStride + (x / 2) * uPlane.pixelStride, cu.toByte())
          vOut.put((y / 2) * vPlane.rowStride + (x / 2) * vPlane.pixelStride, cv.toByte())
        }
      }
    }
  }

  /** YUV_420_888 三平面 → 连续 NV12（Y 全量 + UV 交错，色度取每 2×2 的第一个样本）。 */
  private fun fillNv12FromYuv(
    target: ByteBuffer,
    planes: Array<android.media.Image.Plane>,
    frameWidth: Int,
    frameHeight: Int,
  ): Boolean {
    val w = minOf(frameWidth, width)
    val h = minOf(frameHeight, height)
    if (w <= 0 || h <= 0) return false
    val size = width * height * 3 / 2
    if (target.capacity() < size) return false

    val yPlane = planes[0]
    val uPlane = planes[1]
    val vPlane = planes[2]
    val yBuf = yPlane.buffer.duplicate()
    val uBuf = uPlane.buffer.duplicate()
    val vBuf = vPlane.buffer.duplicate()
    val yBase = yBuf.position()
    val uBase = uBuf.position()
    val vBase = vBuf.position()

    val yOut = ByteArray(width * height)
    for (y in 0 until h) {
      val rowStart = yBase + y * yPlane.rowStride
      for (x in 0 until w) {
        val at = rowStart + x * yPlane.pixelStride
        if (at >= 0 && at < yBuf.capacity()) {
          yOut[y * width + x] = yBuf.get(at)
        }
      }
      for (x in w until width) {
        yOut[y * width + x] = yOut[y * width + w - 1]
      }
    }
    for (y in h until height) {
      System.arraycopy(yOut, (h - 1) * width, yOut, y * width, width)
    }

    val uvOut = ByteArray(width * height / 2)
    var uvAt = 0
    for (y in 0 until height step 2) {
      for (x in 0 until width step 2) {
        val srcY = minOf(y, h - 1)
        val srcX = minOf(x, w - 1)
        val uAt = uBase + (srcY / 2) * uPlane.rowStride + (srcX / 2) * uPlane.pixelStride
        val vAt = vBase + (srcY / 2) * vPlane.rowStride + (srcX / 2) * vPlane.pixelStride
        // 越界（对齐填充区）时回落中性值 128，避免整块偏色。
        uvOut[uvAt] = if (uAt < uBuf.capacity()) uBuf.get(uAt) else 128.toByte()
        uvOut[uvAt + 1] = if (vAt < vBuf.capacity()) vBuf.get(vAt) else 128.toByte()
        uvAt += 2
      }
    }

    target.clear()
    target.put(yOut)
    target.put(uvOut)
    return true
  }

  /** YUV_420_888 三平面 → 编码器的 Flexible 输入画面（按目标 plane 跨距逐行）。 */
  private fun fillFlexibleFromYuv(
    target: android.media.Image,
    planes: Array<android.media.Image.Plane>,
    frameWidth: Int,
    frameHeight: Int,
  ) {
    val w = minOf(frameWidth, target.width)
    val h = minOf(frameHeight, target.height)
    val sources = arrayOf(planes[0], planes[1], planes[2])
    for (p in 0 until 3) {
      val src = sources[p].buffer.duplicate()
      val srcBase = src.position()
      val srcRowStride = sources[p].rowStride
      val srcPixelStride = sources[p].pixelStride
      val dst = target.planes[p].buffer
      val dstRowStride = target.planes[p].rowStride
      val dstPixelStride = target.planes[p].pixelStride
      val planeWidth = if (p == 0) w else w / 2
      val planeHeight = if (p == 0) h else h / 2
      for (y in 0 until planeHeight) {
        for (x in 0 until planeWidth) {
          val at = srcBase + y * srcRowStride + x * srcPixelStride
          if (at >= src.capacity()) continue
          val value = src.get(at)
          val dstAt = y * dstRowStride + x * dstPixelStride
          if (dstAt < dst.capacity()) dst.put(dstAt, value)
        }
      }
    }
  }

  private fun fail(reason: String) {
    Log.w(TAG, reason)
    release()
    onFailure?.invoke(reason)
  }

  private fun encoderName(): String? {
    val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
    val encoder = list.codecInfos.firstOrNull { info ->
      info.isEncoder && info.supportedTypes.any { it.equals(MIME, true) }
    }
    return encoder?.name
  }
}
